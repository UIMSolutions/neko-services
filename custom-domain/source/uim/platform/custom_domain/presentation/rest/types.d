/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The records that the REST API exchanges, as typed values.
///
/// Reading is tolerant: a member that the server does not send, or sends as null, keeps its default,
/// and unknown members are ignored. So a client and a server of different versions understand each other.
/// Points in time are ISO 8601 texts, "" if not set.
module uim.platform.custom_domain.presentation.rest.types;

import std.traits : FieldNameTuple;
import vibe.data.json : Json;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.support.framework : isObject;

mixin(ShowModule!());

@safe:

/// A value from JSON, or its default.
private T valueOf(T)(Json v) @trusted {
  static if (is(T == string))
    return v.type == Json.Type.string ? v.get!string : "";
  else static if (is(T == bool))
    return v.type == Json.Type.bool_ && v.get!bool;
  else static if (is(T == long))
    return v.type == Json.Type.int_ ? v.get!long : v.type == Json.Type.float_ ? cast(long) v.get!double : 0;
  else static if (is(T == U[], U)) {
    T list;
    if (v.type == Json.Type.array)
      foreach (e; v)
        list ~= valueOf!U(e);
    return list;
  } else static if (is(T == V[string], V)) {
    T map;
    if (v.isObject)
      foreach (string name, e; v)
        map[name] = valueOf!V(e);
    return map;
  } else
    return T.fromJson(v);
}

private Json jsonOf(T)(const T v) @trusted {
  static if (is(T == string) || is(T == bool) || is(T == long))
    return Json(v);
  else static if (is(T == U[], U)) {
    auto list = Json.emptyArray;
    foreach (e; v)
      list ~= jsonOf!U(e);
    return list;
  } else static if (is(T == V[string], V)) {
    auto map = Json.emptyObject;
    foreach (name, e; v)
      map[name] = jsonOf!V(e);
    return map;
  } else
    return v.toJson;
}

/// Conversion of a struct from and to JSON, used by vibe.web.rest.
mixin template JsonRecord() {
  static typeof(this) fromJson(Json j) @safe {
    typeof(this) r;
    static foreach (name; FieldNameTuple!(typeof(this)))
      if (j.isObject && name in j)
        __traits(getMember, r, name) = valueOf!(typeof(__traits(getMember, r, name)))(j[name]);
    return r;
  }

  Json toJson() const @safe {
    auto j = Json.emptyObject;
    static foreach (name; FieldNameTuple!(typeof(this)))
      j[name] = jsonOf!(typeof(__traits(getMember, typeof(this).init, name)))(__traits(getMember, this, name));
    return j;
  }
}

/// A new or changed record: only the members that were set are sent, all others keep
/// their default (new) or their value (change).
struct Draft(TInput) {
  string id; /// of a new user, role or tenant; ignored elsewhere
  Changes!TInput changes;

  /// draft.set!"name"("…").set!"ttl"(300)
  ref Draft set(string member, V)(V value) return {
    __traits(getMember, changes.values, member) = value;
    changes.set(member);
    return this;
  }

  Json toJson() const @safe {
    auto j = Json.emptyObject;
    if (id.length)
      j["id"] = id;
    static foreach (name; FieldNameTuple!TInput)
      if (changes.has(name))
        j[name] = jsonOf!(typeof(__traits(getMember, TInput.init, name)))(__traits(getMember, changes.values, name));
    return j;
  }

  static Draft fromJson(Json j) @safe {
    Draft d;
    d.id = "id" in j ? valueOf!string(j["id"]) : "";
    static foreach (name; FieldNameTuple!TInput)
      if (name in j)
        d.set!name(valueOf!(typeof(__traits(getMember, TInput.init, name)))(j[name]));
    return d;
  }
}

/// A draft with every member of an input.
Draft!TInput draftOf(TInput)(TInput values, string id = "") {
  Draft!TInput d;
  d.id = id;
  static foreach (name; FieldNameTuple!TInput)
    d.set!name(__traits(getMember, values, name));
  return d;
}

/// A page of a list. nextSkip: 0 = the last one.
struct Page(T) {
  T[] items;
  long totalCount;
  long nextSkip;
  mixin JsonRecord;
}

struct DomainRow {
  string id, tenantId, domainName, status, environment, organizationId, spaceId, activeCertificateId, certificateName,
    tlsConfigurationId, tlsConfigurationName, sharedWithOrgs, createdAt, createdBy, updatedAt, updatedBy;
  bool isShared, clientAuthEnabled;
  long mappingCount;
  mixin JsonRecord;
}

struct PrivateKeyRow {
  string id, tenantId, subject, algorithm, status, csrPem, publicKeyFingerprint, createdAt, createdBy, updatedAt, updatedBy;
  string[] domains;
  bool managed;
  long keySize, certificateCount;
  mixin JsonRecord;
}

struct CertificateRow {
  string id, tenantId, name, keyId, keySubject, type, status, certificatePem, subjectDn, issuerDn, serialNumber, fingerprint,
    validFrom, validTo, activatedAt, createdAt, createdBy, updatedAt, updatedBy;
  string[] activatedDomains;
  long daysRemaining;
  mixin JsonRecord;
}

struct TlsConfigurationRow {
  string id, tenantId, name, description, minProtocolVersion, maxProtocolVersion, createdAt, createdBy, updatedAt, updatedBy;
  string[] cipherSuites;
  bool http2Enabled, hstsEnabled, hstsIncludeSubDomains;
  long hstsMaxAge, domainCount;
  mixin JsonRecord;
}

struct MappingRow {
  string id, tenantId, customDomainId, domainName, customRoute, standardRoute, mappingType, status, applicationName,
    organizationId, spaceId, createdAt, createdBy, updatedAt, updatedBy;
  mixin JsonRecord;
}

struct TrustedCertificateRow {
  string id, tenantId, customDomainId, domainName, certificatePem, subjectDn, issuerDn, serialNumber, fingerprint, status,
    authMode, validFrom, validTo, createdAt, createdBy, updatedAt, updatedBy;
  mixin JsonRecord;
}

struct DnsRecordRow {
  string id, tenantId, customDomainId, domainName, recordType, hostname, value, validationStatus, lastValidatedAt, createdAt,
    createdBy, updatedAt, updatedBy;
  long ttl;
  mixin JsonRecord;
}

struct TenantRow {
  string id, name, description, plan, status, adminUser, contactEmail, createdAt, createdBy, updatedAt, updatedBy;
  long maxDomains, maxCertificates, maxUsers, domainQuota, certificateQuota, userQuota, domainCount, userCount;
  mixin JsonRecord;
}

/// password is sent, but never answered.
struct UserInput {
  string displayName, email, language, password;
  string[] roles;
  bool locked;
}

struct UserRow {
  string id, tenantId, displayName, email, language, lastLoginAt, createdAt, createdBy, updatedAt, updatedBy;
  string[] roles, scopes;
  bool locked, temporarilyLocked;
  long failedLogins;
  mixin JsonRecord;
}

struct RoleRow {
  string id, tenantId, name, description, createdAt, createdBy, updatedAt, updatedBy;
  string[] scopes;
  bool builtIn;
  long userCount;
  mixin JsonRecord;
}

struct LogRow {
  string id, tenantId, category, severity, eventType, subject, actor, message, details, createdAt;
  mixin JsonRecord;
}

struct StatisticsRow {
  string tenantId, overallHealth;
  long domains, activeDomains, certificates, activeCertificates, expiringCertificates, expiredCertificates, keys,
    tlsConfigurations, mappings, activeMappings, trustedCertificates, dnsRecords, unverifiedDnsRecords, domainQuota, certificateQuota;
  mixin JsonRecord;
}

struct SettingsRow {
  string tenantId, defaultLanguage, updatedAt, updatedBy;
  long expiryWarningDays, logRetentionDays;
  mixin JsonRecord;
}

struct NotificationRow {
  string id, kind, priority, title, description, createdAt, targetType, targetId;
  mixin JsonRecord;
}

struct SearchRow {
  string type, id, title, description;
  long score;
  mixin JsonRecord;
}

struct PurgeRow {
  long entries;
  mixin JsonRecord;
}

/// Domains that a certificate is activated on.
struct ActivationBody {
  string[] domains;
  mixin JsonRecord;
}

struct ImportProblemRow {
  string resource, message;
  long row;
  mixin JsonRecord;
}

struct ImportReport {
  long created, updated, skipped;
  ImportProblemRow[] problems;
  mixin JsonRecord;
}

struct RestoreReport {
  long tenants, records;
  string createdAt;
  mixin JsonRecord;
}

// ── login ─────────────────────────────────────────────────────────────────

struct Credentials {
  string username, password;
  string tenant; /// "" = the provider tenant
  mixin JsonRecord;
}

struct LoginUser {
  string id, displayName, email, language, tenant;
  string[] roles, scopes;
  mixin JsonRecord;
}

struct LoginAnswer {
  string access_token, token_type;
  long expires_in; /// seconds
  LoginUser user;
  mixin JsonRecord;
}

struct Me {
  bool authenticated;
  string mode, user, displayName, tenant, language, email;
  string[] scopes, roles;
  mixin JsonRecord;
}

struct AuthConfig {
  string mode, loginUrl, defaultTenant, defaultLanguage;
  bool loginRequired;
  string[] languages;
  mixin JsonRecord;
}

struct PasswordChange {
  string currentPassword, newPassword;
  mixin JsonRecord;
}

// ── health ────────────────────────────────────────────────────────────────

struct ComponentStatus {
  string status, kind;
  mixin JsonRecord;
}

struct HealthAnswer {
  string status; /// UP, DOWN
  string service, mode, storage, security;
  ComponentStatus[string] components;
  mixin JsonRecord;
}

///
unittest {
  import vibe.data.json : deserializeJson, parseJsonString, serializeToJson;

  auto r = deserializeJson!CertificateRow(parseJsonString(
      `{"id": "c", "activatedDomains": ["a.b"], "daysRemaining": null, "validTo": null, "surprise": {"x": 1}}`));
  assert(r.id == "c" && r.activatedDomains == ["a.b"] && r.daysRemaining == 0 && r.validTo == "");
  auto p = deserializeJson!(Page!DnsRecordRow)(parseJsonString(`{"items": [{"ttl": 60}, {"ttl": 300}], "totalCount": 2}`));
  assert(p.items.map!(i => i.ttl).array == [60, 300] && p.totalCount == 2 && p.nextSkip == 0);

  Draft!DnsRecordInput d;
  d.set!"hostname"("www").set!"ttl"(60);
  assert(serializeToJson(d) == parseJsonString(`{"hostname": "www", "ttl": 60}`));
  assert(deserializeJson!(Draft!DnsRecordInput)(serializeToJson(d)) == d);
  assert(draftOf(RoleInput("R", "", ["Read"]), "r").toJson == parseJsonString(
      `{"id": "r", "name": "R", "description": "", "scopes": ["Read"]}`));
}
