/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Export and import of projects, texts with their translations and the
/// glossary, without jobs, users, roles, tenants and the audit log (that is
/// what a backup is for). The file formats are adapters of IExchangeFormat.
/// A table of texts (CSV) has a column "translation:<language>" per target
/// language instead of the nested translations.
///
/// An import goes through the same use cases as every other change, so all
/// rules, quotas and the audit log apply. Ids are kept, so that references
/// between the records stay valid in another tenant.
module uim.platform.translation.application.usecases.exchange;

import std.traits : FieldNameTuple, Unqual;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// Most records of one import: it runs in one piece.
enum size_t maxImportRows = 5000;

/// Column of a table with the translation into a language.
private enum string translationColumn = "translation:";

class ExchangeDataUseCase : TranslationInteractor, IExchangeData {
  protected TranslationPorts ports;
  protected IExchangeFormat[] formats;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    TranslationPorts ports, IExchangeFormat[] formats) {
    super(repos, clock, audit, unitOfWork, policy);
    this.ports = ports;
    this.formats = formats;
  }

  protected IExchangeFormat formatOf(DataFormat format) {
    foreach (f; formats)
      if (f.format == format)
        return f;
    throw TranslationException.invalid("error.invalidValue", "format", cast(string) format, domainEnumValues!DataFormat.join(", "));
  }

  // ── export ─────────────────────────────────────────────────────────────

  string exportData(TenantId t, string resource, DataFormat format, const Caller caller) {
    caller.require(readScope);
    requireResource(resource, format == DataFormat.csv);
    ExchangeDocument d;
    d.tenant = t.value;
    d.createdAt = now;
    foreach (name; resource.length ? [resource] : exchangedResources) {
      auto table = ExchangeTable(name, columnsOf(name), rowsOf(t, name, caller));
      d.tables ~= format == DataFormat.csv && name == "texts" ? flat(table, t, caller) : table;
    }
    auto text = formatOf(format).encode(d);
    emit("data.exported", t, caller.user, resource.length ? resource : "all", ["records": d.tables.map!(x => x.rows.length).sum.to!string]);
    return text;
  }

  /// Translations as columns.
  private ExchangeTable flat(ExchangeTable table, TenantId t, const Caller caller) {
    table.columns = table.columns.filter!(c => c != "translations").array;
    foreach (language; ports.projects.list(t, caller).map!(p => p.targetLanguages).join.sort.uniq) {
      table.columns ~= translationColumn ~ language;
      foreach (ref row; table.rows)
        row[translationColumn ~ language] = ExchangeValue.of(translationFor(translationsOf(row), language).text);
    }
    return table;
  }

  private static string[] columnsOf(string resource) {
    switch (resource) {
    case "projects":
      return ["id", FieldNameTuple!ProjectInput, "status"];
    case "texts":
      return ["id", FieldNameTuple!ProjectTextInput, "translations"];
    default:
      return ["id", FieldNameTuple!GlossaryEntryInput];
    }
  }

  protected ExchangeRow[] rowsOf(TenantId t, string resource, const Caller caller) {
    ExchangeRow[] rows(E)(E[] entities) {
      auto columns = columnsOf(resource);
      return entities.map!(e => toRow(e, columns)).array;
    }

    switch (resource) {
    case "projects":
      return rows(ports.projects.list(t, caller));
    case "texts":
      return rows(ports.texts.list(t, caller));
    default:
      return rows(ports.glossary.list(t, caller));
    }
  }

  private static ExchangeValue valueFrom(T)(const T v) {
    alias M = Unqual!T;
    static if (is(M == enum))
      return ExchangeValue.of(cast(string) v);
    else static if (is(M : const(TextTranslation)[]))
      return ExchangeValue.of(v.map!(x => memberRow(x)).array);
    else static if (is(M == string) || is(M == bool) || is(M : const(string)[]))
      return ExchangeValue.of(v);
    else static if (is(M == struct))
      return ExchangeValue.of(v.value);
    else
      return ExchangeValue.of(cast(long) v);
  }

  private static ExchangeRow memberRow(const TextTranslation x) {
    ExchangeRow row;
    static foreach (name; FieldNameTuple!TextTranslation)
      row[name] = valueFrom(__traits(getMember, x, name));
    return row;
  }

  private static ExchangeRow toRow(E)(const E e, const string[] columns) {
    ExchangeRow row = ["id": ExchangeValue.of(e.id.value)];
    static foreach (name; FieldNameTuple!E)
      if (name != "id" && columns.canFind(name))
        row[name] = valueFrom(__traits(getMember, e, name));
    return row;
  }

  // ── import ─────────────────────────────────────────────────────────────

  ImportResult importData(TenantId t, string resource, DataFormat format, string data, bool overwrite, const Caller caller) {
    caller.require(writeScope);
    requireResource(resource, format == DataFormat.csv);
    ExchangeRow[][string] rows;
    foreach (table; formatOf(format).decode(data, resource).tables)
      if (resource.length == 0 || resource == table.resource)
        rows[table.resource] ~= table.rows;
    if (rows.byValue.map!(r => r.length).sum > maxImportRows)
      throw TranslationException.invalid("error.importSize", maxImportRows.to!string);

    ImportResult result;
    TranslationProjectId[] archived; // after their texts: archived projects are read-only
    ports.texts.bulk(() {
      if (auto list = "projects" in rows)
        importRows(t, "projects", *list, overwrite, caller, result, ports.projects, (TranslationProject e, ExchangeRow row) {
          auto status = row.valueOf("status").text;
          if (status == ProjectStatus.archived)
            archived ~= e.id;
          else if (status.length && status != ProjectStatus.draft && e.status == ProjectStatus.draft)
            ports.projects.activate(t, e.id, caller);
        });
      if (auto list = "texts" in rows)
        importRows(t, "texts", *list, overwrite, caller, result, ports.texts, (ProjectText e, ExchangeRow row) {
          // of a table only what differs: the rest keeps its quality and provider
          auto wanted = (translationsOf(row) ~ flatTranslationsOf(row).filter!(x => x.text != translationFor(e.translations,
              x.language).text).array).filter!(x => x.text.strip.length > 0).array;
          if (wanted.length)
            ports.texts.putTranslations(t, e.id, wanted, caller);
        });
      if (auto list = "glossaries" in rows)
        importRows(t, "glossaries", *list, overwrite, caller, result, ports.glossary, null);
    });
    foreach (id; archived)
      if (!ports.projects.get(t, id, caller).isArchived)
        ports.projects.archive(t, id, caller);
    emit("data.imported", t, caller.user, resource.length ? resource : "all", [
        "created": result.created.to!string, "updated": result.updated.to!string, "skipped": result.skipped.to!string,
        "refused": result.problems.length.to!string
      ]);
    return result;
  }

  private static void requireResource(string resource, bool needed) {
    if (needed ? !exchangedResources.canFind(resource) : resource.length && !exchangedResources.canFind(resource))
      throw TranslationException.invalid("error.invalidValue", "@term.resource", resource, exchangedResources.join(", "));
  }

  private void importRows(TEntity, TId, TInput)(TenantId t, string resource, ExchangeRow[] rows, bool overwrite, const Caller caller,
    ref ImportResult result, IManageResource!(TEntity, TId, TInput) port, scope void delegate(TEntity, ExchangeRow) @safe after) {
    bool[string] known;
    foreach (e; port.list(t, caller))
      known[e.id.value] = true;
    auto who = Caller(caller.user, caller.scopes.dup, caller.trusted);
    foreach (i, row; rows) {
      try {
        auto id = row.valueOf("id").text.strip;
        auto exists = (id in known) !is null;
        if (exists && !overwrite) {
          result.skipped++;
          continue;
        }
        auto changes = changesOfRow!TInput(row);
        auto saved = exists ? port.update(UpdateCommand!TInput(t, who, id, changes))
          : port.create(CreateCommand!TInput(t, who, id, changes));
        known[saved.id.value] = true;
        if (exists)
          result.updated++;
        else
          result.created++;
        if (after !is null)
          after(saved, row);
      } catch (TranslationException e)
        result.problems ~= ImportProblem(resource, i + 1, e);
    }
  }

  /// The nested translations. Formats without types give numbers and flags as texts.
  private static TextTranslation[] translationsOf(const ExchangeRow row) {
    auto given = row.valueOf("translations");
    if (given.kind == ValueKind.text && given.text.strip.length)
      throw TranslationException.invalid("error.importFormat");
    TextTranslation[] result;
    foreach (x; given.rows) {
      TextTranslation n;
      static foreach (name; FieldNameTuple!TextTranslation) {
        {
          alias M = typeof(__traits(getMember, n, name));
          auto text = x.valueOf(name).text;
          static if (is(M == TranslationProvider))
            __traits(getMember, n, name) = parseDomainEnumOr!TranslationProvider(text, TranslationProvider.companyMltr, name);
          else static if (is(M == string))
            __traits(getMember, n, name) = text;
          else
            __traits(getMember, n, name) = parsed!M(name, text);
        }
      }
      n.qualityScore = clamp(n.qualityScore, 0, 100);
      n.glossaryHits = clamp(n.glossaryHits, 0, 100_000);
      result ~= n;
    }
    return result;
  }

  /// The columns "translation:<language>", which count as written by a person.
  private static TextTranslation[] flatTranslationsOf(const ExchangeRow row) {
    TextTranslation[] result;
    foreach (name, v; row)
      if (name.startsWith(translationColumn) && v.kind == ValueKind.text)
        result ~= TextTranslation(normalizeLanguage(name[translationColumn.length .. $]), v.text, TranslationProvider.companyMltr, 100,
          0, true);
    return result;
  }

  /// A number or flag; empty: 0 or false.
  private static M parsed(M)(string name, string text) {
    auto given = text.strip;
    try
      return given.length == 0 ? M.init : given.toLower.to!M;
    catch (ConvException)
      throw TranslationException.invalid("error.importValue", name, text);
  }

  private static Changes!TInput changesOfRow(TInput)(ExchangeRow row) {
    Changes!TInput c;
    static foreach (name; FieldNameTuple!TInput) {
      if (auto given = name in row) {
        alias M = typeof(__traits(getMember, c.values, name));
        static if (is(M == string)) {
          __traits(getMember, c.values, name) = given.asText;
          if (given.kind != ValueKind.missing)
            c.set(name);
        } else static if (is(M == string[])) {
          __traits(getMember, c.values, name) = given.asList;
          c.set(name);
        } else if (given.text.strip.length) {
          __traits(getMember, c.values, name) = parsed!M(name, given.text);
          c.set(name);
        }
      }
    }
    return c;
  }
}
