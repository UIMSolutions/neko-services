/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Export and import of the custom domain resources, without users, roles,
/// tenants and the audit log (that is what a backup is for). The file formats
/// are adapters of IExchangeFormat.
///
/// An import goes through the same use cases as every other change, so all
/// rules, quotas and the audit log apply. Ids are kept, so that references
/// between the records stay valid in another tenant.
module uim.platform.custom_domain.application.usecases.exchange;

import std.traits : FieldNameTuple;
import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

/// Most records of one import: it runs in one piece.
enum size_t maxImportRows = 5000;

class ExchangeDataUseCase : CustomDomainInteractor, IExchangeData {
  protected CustomDomainPorts ports;
  protected IExchangeFormat[] formats;

  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy,
    CustomDomainPorts ports, IExchangeFormat[] formats) {
    super(repos, clock, audit, unitOfWork, policy);
    this.ports = ports;
    this.formats = formats;
  }

  protected IExchangeFormat formatOf(DataFormat format) {
    foreach (f; formats)
      if (f.format == format)
        return f;
    throw CustomDomainException.invalid("error.invalidValue", "format", cast(string) format, domainEnumValues!DataFormat.join(", "));
  }

  string exportData(TenantId t, string resource, DataFormat format, const Caller caller) {
    caller.require(readScope);
    requireResource(resource, format == DataFormat.csv);
    ExchangeDocument d;
    d.tenant = t.value;
    d.createdAt = now;
    foreach (name; resource.length ? [resource] : exchangedResources)
      d.tables ~= ExchangeTable(name, columnsOf(name), rowsOf(t, name, caller));
    auto text = formatOf(format).encode(d);
    emit("data.exported", t, caller.user, resource.length ? resource : "all", ["records": d.tables.map!(x => x.rows.length).sum.to!string]);
    return text;
  }

  ImportResult importData(TenantId t, string resource, DataFormat format, string data, bool overwrite, const Caller caller) {
    caller.require(writeScope);
    requireResource(resource, format == DataFormat.csv);
    auto d = formatOf(format).decode(data, resource);
    ExchangeRow[][string] rows;
    foreach (table; d.tables)
      if (resource.length == 0 || resource == table.resource)
        rows[table.resource] ~= table.rows;
    if (rows.byValue.map!(r => r.length).sum > maxImportRows)
      throw CustomDomainException.invalid("error.importSize", maxImportRows.to!string);

    ImportResult result;
    batch(() {
      foreach (name; exchangedResources)
        if (auto list = name in rows)
          importRows(t, name, *list, overwrite, caller, result);
    });
    emit("data.imported", t, caller.user, resource.length ? resource : "all", [
        "created": result.created.to!string, "updated": result.updated.to!string, "skipped": result.skipped.to!string,
        "refused": result.problems.length.to!string
      ]);
    return result;
  }

  private static void requireResource(string resource, bool needed) {
    if (needed ? !exchangedResources.canFind(resource) : resource.length && !exchangedResources.canFind(resource))
      throw CustomDomainException.invalid("error.invalidValue", "@term.resource", resource, exchangedResources.join(", "));
  }

  // ── resources ─────────────────────────────────────────────────────────────

  private static string[] columns(TInput)(string[] more...) {
    return ["id"] ~ [FieldNameTuple!TInput] ~ more;
  }

  private static string[] columnsOf(string resource) {
    switch (resource) {
    case "tls-configurations":
      return columns!TlsConfigurationInput;
    case "domains":
      return columns!CustomDomainInput("status");
    case "keys":
      return columns!PrivateKeyInput.filter!(c => c != "managed").array; // the private key stays here
    case "certificates":
      return columns!CertificateInput("activatedDomains");
    case "mappings":
      return columns!DomainMappingInput;
    case "trusted-certificates":
      return columns!TrustedCertificateInput;
    default:
      return columns!DnsRecordInput;
    }
  }

  protected ExchangeRow[] rowsOf(TenantId t, string resource, const Caller caller) {
    ExchangeRow[] rows(E)(E[] entities) {
      return entities.map!(e => toRow(e, columnsOf(resource))).array;
    }

    switch (resource) {
    case "tls-configurations":
      return rows(ports.tlsConfigurations.list(t, caller));
    case "domains":
      return rows(ports.domains.list(t, caller));
    case "keys":
      return rows(ports.keys.list(t, caller));
    case "certificates":
      return rows(ports.certificates.list(t, caller));
    case "mappings":
      return rows(ports.mappings.list(t, caller));
    case "trusted-certificates":
      return rows(ports.trustedCertificates.list(t, caller));
    default:
      return rows(ports.dnsRecords.list(t, caller));
    }
  }

  private static ExchangeRow toRow(E)(const E e, const string[] columns) {
    ExchangeRow row = ["id": ExchangeValue.of(e.id.value)];
    static foreach (name; FieldNameTuple!E) {
      if (name != "id" && columns.canFind(name)) {
        alias M = typeof(__traits(getMember, E, name));
        auto v = __traits(getMember, e, name);
        static if (is(M == enum))
          row[name] = ExchangeValue.of(cast(string) v);
        else static if (is(M == struct))
          row[name] = ExchangeValue.of(v.value);
        else static if (is(M == string) || is(M == bool) || is(M == string[]))
          row[name] = ExchangeValue.of(v);
        else
          row[name] = ExchangeValue.of(cast(long) v);
      }
    }
    return row;
  }

  protected void importRows(TenantId t, string resource, ExchangeRow[] rows, bool overwrite, const Caller caller, ref ImportResult result) {
    void each(TEntity, TId, TInput)(IManageResource!(TEntity, TId, TInput) port,
      scope void delegate(TId id, ExchangeRow row) @safe after = null) {
      foreach (i, row; rows) {
        try {
          auto id = row.valueOf("id").text.strip;
          auto known = id.length && port.list(t, caller).any!(e => e.id.value == id);
          if (known && !overwrite) {
            result.skipped++;
            continue;
          }
          auto changes = changesOfRow!TInput(row);
          auto who = Caller(caller.user, caller.scopes.dup, caller.trusted);
          auto saved = known ? port.update(UpdateCommand!TInput(t, who, id, changes)).id
            : port.create(CreateCommand!TInput(t, who, id, changes)).id;
          if (known)
            result.updated++;
          else
            result.created++;
          if (after !is null)
            after(saved, row);
        } catch (CustomDomainException e)
          result.problems ~= ImportProblem(resource, i + 1, e);
      }
    }

    switch (resource) {
    case "tls-configurations":
      return each(ports.tlsConfigurations);
    case "domains":
      return each(ports.domains, (CustomDomainId id, ExchangeRow row) {
        auto status = row.valueOf("status").text;
        if (status == DomainStatus.active)
          ports.domains.activate(t, id, caller);
        else if (status == DomainStatus.deactivated)
          ports.domains.deactivate(t, id, caller);
      });
    case "keys":
      return each(ports.keys);
    case "certificates":
      return each(ports.certificates, (CertificateId id, ExchangeRow row) {
        auto domains = row.valueOf("activatedDomains").asList;
        if (domains.length)
          ports.certificates.activate(t, id, domains, caller);
      });
    case "mappings":
      return each(ports.mappings);
    case "trusted-certificates":
      return each(ports.trustedCertificates);
    default:
      return each(ports.dnsRecords);
    }
  }

  private static Changes!TInput changesOfRow(TInput)(ExchangeRow row) {
    Changes!TInput c;
    static foreach (name; FieldNameTuple!TInput) {
      if (auto given = name in row) {
        alias M = typeof(__traits(getMember, c.values, name));
        auto text = given.text.strip;
        static if (is(M == string)) {
          __traits(getMember, c.values, name) = text;
          // a chain can be replaced, not removed
          if (given.kind != ValueKind.missing && (text.length || name != "certificatePem"))
            c.set(name);
        } else static if (is(M == string[])) {
          __traits(getMember, c.values, name) = given.asList;
          c.set(name);
        } else if (text.length) {
          try {
            static if (is(M == bool))
              __traits(getMember, c.values, name) = text.toLower.to!bool;
            else
              __traits(getMember, c.values, name) = text.to!long;
          } catch (ConvException)
            throw CustomDomainException.invalid("error.importValue", name, text);
          c.set(name);
        }
      }
    }
    return c;
  }
}
