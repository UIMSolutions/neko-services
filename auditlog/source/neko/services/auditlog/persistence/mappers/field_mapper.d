/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.mappers.field_mapper;

import std.datetime.systime : SysTime;
import std.datetime.timezone : UTC;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// Maps a flat entity field by field. Handles text, numbers, flags, times, ids and text lists.
struct FieldMapper(T) {
  static Json toRecord(const T entity) {
    auto r = Json.emptyObject;
    static foreach (i, name; FieldNameTuple!T) {{
      alias F = typeof(T.tupleof[i]);
      static if (is(F == SysTime))
        r[name] = timeToText(entity.tupleof[i]);
      else static if (is(F == string[]))
        r[name] = stringsToJson(entity.tupleof[i]);
      else static if (__traits(hasMember, F, "isAssigned"))
        r[name] = entity.tupleof[i].idText;
      else
        r[name] = entity.tupleof[i];
    }}
    return r;
  }

  static T fromRecord(Json r) {
    T entity;
    static foreach (i, name; FieldNameTuple!T) {{
      alias F = typeof(T.tupleof[i]);
      static if (is(F == SysTime))
        entity.tupleof[i] = fieldTime(r, name);
      else static if (is(F == string[]))
        entity.tupleof[i] = fieldStrings(r, name);
      else static if (is(F == string))
        entity.tupleof[i] = fieldString(r, name);
      else static if (is(F == bool))
        entity.tupleof[i] = fieldBool(r, name, T.init.tupleof[i]);
      else static if (is(F == long))
        entity.tupleof[i] = fieldLong(r, name);
      else static if (__traits(hasMember, F, "isAssigned"))
        entity.tupleof[i] = toId!F(fieldString(r, name));
      else
        static assert(false, "FieldMapper cannot map " ~ F.stringof);
    }}
    return entity;
  }
}
///
unittest {
  auto u = AuditUser(toId!TenantId("t"));
  u.userName = "jane";
  u.roles = ["auditor"];
  u.active = false;
  auto back = FieldMapper!AuditUser.fromRecord(FieldMapper!AuditUser.toRecord(u));
  assert(back.id == u.id && back.userName == "jane" && back.roles == ["auditor"] && !back.active);
  assert(back.createdAt.stdTime == u.createdAt.stdTime);
}
