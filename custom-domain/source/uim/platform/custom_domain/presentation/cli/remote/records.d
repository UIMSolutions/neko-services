/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The typed resources of the REST API behind one interface with texts, as a command line needs it.
module uim.platform.custom_domain.presentation.cli.remote.records;

import std.traits : FieldNameTuple;
import vibe.data.json : Json;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.presentation.cli.remote.arguments;
import uim.platform.custom_domain.presentation.rest;
import uim.platform.custom_domain.support.files : readSource;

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

private class LogRecords : IRecords {
  private ILogApi api;

  this(ILogApi api) {
    this.api = api;
  }

  Json list(ListOptions o) {
    return api.list(o.filter, o.orderby.length ? o.orderby : "createdAt desc", o.search, o.top, o.skip).toJson;
  }

  Json get(string id) {
    return api.get(id).toJson;
  }

  Json create(const string[]) {
    throw new UsageException("the audit log can only be read");
  }

  Json change(string, const string[]) {
    throw new UsageException("the audit log can only be read");
  }

  void remove(string) {
    throw new UsageException("the audit log can only be read, or purged with purge-logs");
  }

  string[] columns() const {
    return ["createdAt", "severity", "eventType", "actor", "message"];
  }
}

IRecords recordsOf(ICustomDomainApi api, string resource) {
  IRecords of(TInput, TRow)(IResourceApi!(TInput, TRow) r, string[] shown...) {
    return new Records!(TInput, TRow)(r, shown.dup);
  }

  switch (resource) {
  case "domains":
    return of(api.domains, "id", "domainName", "status", "environment", "certificateName");
  case "keys":
    return of(api.keys, "id", "subject", "algorithm", "status", "domains");
  case "certificates":
    return of(api.certificates, "id", "name", "status", "validTo", "activatedDomains");
  case "tls-configurations":
    return of(api.tlsConfigurations, "id", "name", "minProtocolVersion", "maxProtocolVersion", "domainCount");
  case "mappings":
    return of(api.mappings, "id", "customRoute", "standardRoute", "status");
  case "trusted-certificates":
    return of(api.trustedCertificates, "id", "domainName", "subjectDn", "status", "validTo");
  case "dns-records":
    return of(api.dnsRecords, "id", "hostname", "recordType", "value", "ttl", "validationStatus");
  case "tenants":
    return of(api.tenants, "id", "name", "plan", "status", "domainCount", "userCount");
  case "users":
    return of(api.users, "id", "displayName", "email", "roles", "locked", "lastLoginAt");
  case "roles":
    return of(api.roles, "id", "name", "scopes", "builtIn", "userCount");
  case "logs":
    return new LogRecords(api.logs);
  default:
    throw new UsageException("unknown resource '" ~ resource ~ "'");
  }
}

///
unittest {
  import std.exception : assertThrown;
  import uim.platform.custom_domain.application.dtos : DnsRecordInput, RoleInput, TlsConfigurationInput;

  auto d = draftFrom!DnsRecordInput(["hostname=www", "value=a=b", "ttl=60"]);
  assert(d.changes.values.ttl == 60 && d.changes.values.value == "a=b" && !d.changes.has("recordType"));
  assert(draftFrom!RoleInput(["id=r", "scopes=Read, Write"], true).id == "r");
  assert(draftFrom!RoleInput(["scopes=Read, Write"]).changes.values.scopes == ["Read", "Write"]);
  assertThrown!UsageException(draftFrom!DnsRecordInput(["ttl=soon"]));
  assertThrown!UsageException(draftFrom!DnsRecordInput(["colour=red"]));
  assertThrown!UsageException(draftFrom!TlsConfigurationInput(["http2Enabled=maybe"]));
  assertThrown!UsageException(draftFrom!DnsRecordInput(["id=x"]));
}
