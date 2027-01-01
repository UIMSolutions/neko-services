/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The typed resources of the REST API behind one interface with texts, as a command line needs it.
module uim.platform.translation.presentation.cli.remote.records;

import std.traits : FieldNameTuple;
import vibe.data.json : Json;
import uim.platform.translation.base;
import uim.platform.translation.presentation.cli.remote.arguments;
import uim.platform.translation.presentation.rest;
import uim.platform.translation.support.files : readSource;

mixin(ShowModule!());

@safe:

struct ListOptions {
  string filter, orderby, search;
  uint top = 100, skip;
}

interface IRecords {
@safe:
  Json list(ListOptions o); /// a page
  Json get(string id);
  Json create(const string[] assignments);
  Json change(string id, const string[] assignments);
  void remove(string id);
  string[] columns() const; /// of a table
}

/// NAME=VALUE texts → the typed members of an input. Throws UsageException.
Draft!TInput draftFrom(TInput)(const string[] assignments, bool withId = false) {
  Draft!TInput d;
  enum string[] names = [FieldNameTuple!TInput];
  foreach (a; assignments) {
    auto sign = a.indexOf('=');
    if (sign <= 0)
      throw new UsageException("'" ~ a ~ "' is not NAME=VALUE");
    auto name = a[0 .. sign];
    string value = a[sign + 1 .. $];
    if (value.startsWith("@"))
      value = readSource(value[1 .. $]);
    if (withId && name == "id") {
      d.id = value;
      continue;
    }
    if (!names.canFind(name))
      throw new UsageException("unknown name '" ~ name ~ "', known: " ~ ((withId ? ["id"] : null) ~ names).join(", "));
    static foreach (member; FieldNameTuple!TInput)
      if (member == name) {
        alias M = typeof(__traits(getMember, TInput.init, member));
        try {
          static if (is(M == string[]))
            d.set!member(value.splitter(',').map!(v => v.strip.idup).filter!(v => v.length > 0).array);
          else
            d.set!member(value.to!M);
        } catch (ConvException)
          throw new UsageException("the value of " ~ name ~ " must be " ~ (is(M == bool) ? "true or false" : "a number") ~ ", not '" ~ value ~ "'");
      }
  }
  return d;
}

private class Records(TInput, TRow) : IRecords {
  private IResourceApi!(TInput, TRow) api;
  private string[] shown;

  this(IResourceApi!(TInput, TRow) api, string[] shown) {
    this.api = api;
    this.shown = shown;
  }

  Json list(ListOptions o) {
    return api.list(o.filter, o.orderby, o.search, o.top, o.skip).toJson;
  }

  Json get(string id) {
    return api.get(id).toJson;
  }

  Json create(const string[] assignments) {
    return api.create(draftFrom!TInput(assignments, true)).toJson;
  }

  Json change(string id, const string[] assignments) {
    return api.change(id, draftFrom!TInput(assignments)).toJson;
  }

  void remove(string id) {
    api.remove(id);
  }

  string[] columns() const {
    return shown.dup;
  }
}

/// Reference data and the audit log: reading only.
private class ReadRecords(TApi) : IRecords {
  private TApi api;
  private string[] shown;
  private string hint;

  this(TApi api, string hint, string[] shown) {
    this.api = api;
    this.hint = hint;
    this.shown = shown;
  }

  Json list(ListOptions o) {
    static if (is(TApi == ILogApi))
      return api.list(o.filter, o.orderby.length ? o.orderby : "createdAt desc", o.search, o.top, o.skip).toJson;
    else {
      if (o.filter.length || o.orderby.length)
        throw new UsageException("this list knows --search, --top and --skip");
      return api.list(o.search, o.top, o.skip).toJson;
    }
  }

  Json get(string id) {
    return api.get(id).toJson;
  }

  Json create(const string[]) {
    throw new UsageException(hint);
  }

  Json change(string, const string[]) {
    throw new UsageException(hint);
  }

  void remove(string) {
    throw new UsageException(hint);
  }

  string[] columns() const {
    return shown.dup;
  }
}

IRecords recordsOf(ITranslationApi api, string resource) {
  IRecords of(TInput, TRow)(IResourceApi!(TInput, TRow) r, string[] shown...) {
    return new Records!(TInput, TRow)(r, shown.dup);
  }

  IRecords reference(TRow)(IReferenceApi!TRow r, string[] shown...) {
    return new ReadRecords!(IReferenceApi!TRow)(r, "reference data can only be read", shown.dup);
  }

  switch (resource) {
  case "projects":
    return of(api.projects, "id", "name", "projectType", "sourceLanguage", "targetLanguages", "status", "completionPercent");
  case "texts":
    return of(api.texts, "id", "name", "projectName", "sourceText", "textType", "status");
  case "glossaries":
    return of(api.glossaries, "id", "sourceTerm", "targetTerm", "sourceLanguage", "targetLanguage", "domainName", "mandatory");
  case "company-mltrs":
    return of(api.companyMltrs, "id", "name", "status", "sourceLanguage", "targetLanguages", "unitCount");
  case "jobs":
    return of(api.jobs, "id", "name", "status", "qualityScore", "statusMessage", "createdAt");
  case "languages":
    return reference(api.languages, "id", "name", "nativeName");
  case "domains":
    return reference(api.domains, "id", "name");
  case "text-types":
    return reference(api.textTypes, "id", "name", "recommendedMaxLength", "description");
  case "providers":
    return reference(api.providers, "id", "name", "available", "description");
  case "tenants":
    return of(api.tenants, "id", "name", "plan", "status", "projectCount", "userCount");
  case "users":
    return of(api.users, "id", "displayName", "email", "roles", "locked", "lastLoginAt");
  case "roles":
    return of(api.roles, "id", "name", "scopes", "builtIn", "userCount");
  case "logs":
    return new ReadRecords!ILogApi(api.logs, "the audit log can only be read, or purged with purge-logs",
      ["createdAt", "severity", "eventType", "actor", "message"]);
  default:
    throw new UsageException("unknown resource '" ~ resource ~ "'");
  }
}

/// The id of the project with this id or name.
string projectId(ITranslationApi api, string idOrName) {
  auto found = api.projects.list("id eq " ~ quoted(idOrName) ~ " or name eq " ~ quoted(idOrName)).items;
  foreach (p; found)
    if (p.id == idOrName)
      return p.id;
  if (found.length != 1)
    throw new UsageException("there is no project '" ~ idOrName ~ "'");
  return found[0].id;
}

/// A text in a filter.
string quoted(string text) {
  return "'" ~ text.replace("'", "''") ~ "'";
}

/// Every text of a project, sorted by name.
TextRow[] textsOf(ITranslationApi api, string project) {
  TextRow[] all;
  uint skip;
  do {
    auto page = api.texts.list("projectId eq " ~ quoted(project), "name", "", 200, skip);
    all ~= page.items;
    skip = cast(uint) page.nextSkip;
  }
  while (skip > 0);
  return all;
}

///
unittest {
  import std.exception : assertThrown;
  import uim.platform.translation.application.dtos : GlossaryEntryInput, ProjectTextInput, RoleInput;

  auto d = draftFrom!ProjectTextInput(["name=SAVE", "sourceText=a=b", "maxLength=60"]);
  assert(d.changes.values.maxLength == 60 && d.changes.values.sourceText == "a=b" && !d.changes.has("context"));
  assert(draftFrom!RoleInput(["id=r", "scopes=Read, Write"], true).id == "r");
  assert(draftFrom!RoleInput(["scopes=Read, Write"]).changes.values.scopes == ["Read", "Write"]);
  assertThrown!UsageException(draftFrom!ProjectTextInput(["maxLength=long"]));
  assertThrown!UsageException(draftFrom!ProjectTextInput(["colour=red"]));
  assertThrown!UsageException(draftFrom!GlossaryEntryInput(["mandatory=maybe"]));
  assertThrown!UsageException(draftFrom!ProjectTextInput(["id=x"]));
  assert(quoted("it's") == "'it''s'");
}
