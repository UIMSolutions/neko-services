/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Typed identifiers. The service keeps its own id template (a string value)
/// instead of the typed identifiers of uim-framework, which are being
/// reworked upstream.
module uim.platform.translation.domain.types.ids;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// A typed, string valued identifier: "" means "not set".
mixin template IdTemplate() {
  string value;

  this(string value) pure nothrow @nogc {
    this.value = value;
  }

  bool isNull() const pure nothrow @nogc {
    return value.length == 0;
  }

  string toString() const pure nothrow @nogc {
    return value;
  }
}

/// The tenant (zone, subaccount) every record belongs to.
struct TenantId {
  mixin IdTemplate;
}

/// A user (the user name of the built-in login, the user id of XSUAA).
struct UserId {
  mixin IdTemplate;
}

struct TenantSettingsId {
  mixin IdTemplate;
}

/// A software translation project.
struct TranslationProjectId {
  mixin IdTemplate;
}

/// A source text of a translation project.
struct ProjectTextId {
  mixin IdTemplate;
}

/// An entry of the company glossary.
struct GlossaryEntryId {
  mixin IdTemplate;
}

/// A file of a translation project.
struct ProjectFileId {
  mixin IdTemplate;
}

/// A company multilingual text repository.
struct CompanyMltrId {
  mixin IdTemplate;
}

/// An XLIFF file of a company MLTR.
struct MltrFileId {
  mixin IdTemplate;
}

/// An asynchronous translation job.
struct TranslationJobId {
  mixin IdTemplate;
}

/// The registry entry of a tenant (its value is the tenant id).
struct TenantEntryId {
  mixin IdTemplate;
}

struct RoleId {
  mixin IdTemplate;
}

struct UserAccountId {
  mixin IdTemplate;
}

struct LogEntryId {
  mixin IdTemplate;
}

/// A new random identifier (UUID v4).
string newResourceId() @trusted {
  import std.uuid : randomUUID;

  return randomUUID().toString;
}

enum size_t maxIdLength = 64;

/// [A-Za-z0-9] followed by up to 63 of [A-Za-z0-9._-] (user names, roles, tenants).
bool isValidId(string id) pure {
  import std.ascii : isAlphaNum;

  return id.length > 0 && id.length <= maxIdLength && isAlphaNum(id[0])
    && id.all!(c => c < 128 && (isAlphaNum(c) || c == '.' || c == '_' || c == '-'));
}

void requireId(string id, string field) {
  if (!isValidId(id))
    throw TranslationException.invalid("error.invalidId", "@field." ~ field, id);
}

/// A requested id, or a generated one.
string idOrNew(string requested, string field = "id") {
  auto id = requested.strip;
  if (id.length == 0)
    return newResourceId();
  requireId(id, field);
  return id;
}

///
unittest {
  assert(newResourceId().length == 36);
  assert(newResourceId() != newResourceId());
  assert(TranslationProjectId("p").value == "p" && TranslationProjectId.init.isNull);
  assert(isValidId("acme-eu") && isValidId("v1.2_a") && !isValidId("-a") && !isValidId("a b") && !isValidId(""));
  assert(!isValidId("ädä") && idOrNew("my-id") == "my-id" && idOrNew("").length == 36);
}
