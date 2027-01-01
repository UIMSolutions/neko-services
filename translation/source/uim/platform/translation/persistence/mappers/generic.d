/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entity ↔ record mapping of the administration entities, derived from the entity declarations at
/// compile time (a new attribute is persisted without further code):
///
///   string, bool, int, long       as is
///   string enums                  their value
///   typed ids (…Id)               their value
///   string[]                      array of strings
///   value objects[]               array of objects
///   name_ (D keywords)            "name"
///
/// Reading is tolerant: missing or unknown values keep their defaults.
module uim.platform.translation.persistence.mappers.generic;

import std.traits : FieldNameTuple;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

private enum string[] auditAttributes = ["tenantId", "id", "createdBy", "createdAt", "updatedBy", "updatedAt"];

/// Record key of an attribute ("scope_" → "scope").
string recordKey(string attribute) pure {
  return attribute.length > 1 && attribute[$ - 1] == '_' ? attribute[0 .. $ - 1] : attribute;
}

private enum bool persisted(string name) = !auditAttributes.canFind(name);

private enum bool isTypedId(M) = is(M == struct) && __traits(hasMember, M, "value");

private enum bool isValueList(M) = is(M == S[], S) && is(S == struct);

private Json toJson(M)(const M v) @trusted {
  static if (is(M == enum))
    return Json(cast(string) v);
  else static if (is(M == string) || is(M == bool) || is(M == int) || is(M == long))
    return Json(v);
  else static if (is(M == string[]))
    return textsJson(v);
  else static if (isTypedId!M)
    return Json(v.value);
  else static if (isValueList!M) {
    auto list = Json.emptyArray;
    foreach (ref item; v) {
      auto o = Json.emptyObject;
      static foreach (name; FieldNameTuple!(typeof(M.init[0])))
        o[recordKey(name)] = toJson(__traits(getMember, item, name));
      list ~= o;
    }
    return list;
  } else
    static assert(false, "cannot persist type " ~ M.stringof);
}

private M fromJson(M)(Json d, string key, M fallback) @trusted {
  static if (is(M == enum))
    return enumField(d, key, fallback);
  else static if (is(M == string))
    return key in d ? textField(d, key) : fallback;
  else static if (is(M == bool))
    return boolField(d, key, fallback);
  else static if (is(M == int) || is(M == long))
    return cast(M) longField(d, key, fallback);
  else static if (is(M == string[]))
    return key in d ? textsField(d, key) : fallback;
  else static if (isTypedId!M)
    return M(textField(d, key));
  else static if (isValueList!M) {
    M list;
    if (key in d && d[key].type == Json.Type.array)
      foreach (o; d[key].get!(Json[])) {
        typeof(M.init[0]) item;
        static foreach (name; FieldNameTuple!(typeof(item)))
          __traits(getMember, item, name) = fromJson(o, recordKey(name), __traits(getMember, item, name));
        list ~= item;
      }
    return list;
  } else
    static assert(false, "cannot read type " ~ M.stringof);
}

Json entityToRecord(E)(const E e) @trusted {
  auto d = auditRecord(e);
  static foreach (name; FieldNameTuple!E)
    static if (persisted!name)
      d[recordKey(name)] = toJson!(typeof(__traits(getMember, E, name)))(__traits(getMember, e, name));
  return d;
}

E recordToEntity(E, TId)(Json d) @trusted {
  E e;
  readAudit!(E, TId)(e, d);
  static foreach (name; FieldNameTuple!E)
    static if (persisted!name)
      __traits(getMember, e, name) = fromJson(d, recordKey(name), __traits(getMember, e, name));
  return e;
}

///
unittest {
  UserAccount u;
  u.id = UserAccountId("ada");
  u.tenantId = TenantId("t");
  u.roles = ["Viewer"];
  u.locked = true;
  u.lastLoginAt = 7;
  u.createdAt = 42;
  auto back = recordToEntity!(UserAccount, UserAccountId)(entityToRecord(u));
  assert(back == u);
  // tolerant reading: unknown enum values and missing members keep the defaults
  auto entry = recordToEntity!(TenantEntry, TenantEntryId)(Json(["id": Json("x"), "plan": Json("galaxy")]));
  assert(entry.plan == TenantPlan.standard && entry.adminUser == "admin" && entry.isActive);
}
