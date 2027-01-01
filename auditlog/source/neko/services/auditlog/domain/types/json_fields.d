/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Defensive accessors for record fields (missing or mistyped fields fall back to defaults).
module neko.services.auditlog.domain.types.json_fields;

import neko.service;
import neko.services.auditlog.domain;

mixin(ShowModule!());

@safe:

string fieldString(Json record, string key, string defaultValue = "") {
  auto v = key in record;
  if (v is null)
    return defaultValue;
  if (v.type == Json.Type.string)
    return v.get!string;
  // YAML turns an unquoted 4711 into a number
  if (v.type == Json.Type.int_ || v.type == Json.Type.bool_ || v.type == Json.Type.float_)
    return v.toString;
  return defaultValue;
}

/// Number, number as text (CSV), or an ISO 8601 time as stdTime.
long fieldLong(Json record, string key, long defaultValue = 0) {
  import std.conv : ConvException;

  auto v = key in record;
  if (v is null)
    return defaultValue;
  if (v.type == Json.Type.int_)
    return v.get!long;
  if (v.type == Json.Type.float_)
    return cast(long) v.get!double;
  if (v.type == Json.Type.string && v.get!string.length) {
    auto text = v.get!string;
    try
      return text.to!long;
    catch (ConvException)
      return textToTime(text, defaultValue);
  }
  return defaultValue;
}

/// stdTime of an ISO 8601 time or date, read as UTC if it names no zone.
long textToTime(string text, long defaultValue = 0) {
  import std.datetime.date : Date, DateTime;
  import std.datetime.timezone : UTC;

  text = text.strip;
  try {
    if (text.length == 10)
      return SysTime(DateTime(Date.fromISOExtString(text)), UTC()).stdTime;
    return SysTime.fromISOExtString(text, UTC()).stdTime;
  } catch (Exception)
    return defaultValue;
}

/// ISO 8601 in UTC; "" for an unset time.
string timeToText(long stdTime) {
  import std.datetime.timezone : UTC;

  return stdTime <= 0 ? "" : SysTime(stdTime, UTC()).toISOExtString;
}

string timeToText(const SysTime time) {
  return timeToText(time.stdTime);
}

/// Reads ISO 8601 text, and the stdTime numbers of earlier versions.
SysTime fieldTime(Json record, string key) {
  import std.datetime.timezone : UTC;

  return SysTime(fieldLong(record, key), UTC());
}

int fieldInt(Json record, string key, int defaultValue = 0) {
  auto v = fieldLong(record, key, defaultValue);
  return v > int.max || v < int.min ? defaultValue : cast(int) v;
}

bool fieldBool(Json record, string key, bool defaultValue = false) {
  auto v = key in record;
  if (v is null)
    return defaultValue;
  if (v.type == Json.Type.string) // CSV
    return v.get!string == "true" || (v.get!string.length == 0 && defaultValue);
  return v.type == Json.Type.bool_ ? v.get!bool : defaultValue;
}

/// Lists are JSON text inside a CSV cell.
private Json listOf(Json record, string key) {
  auto v = key in record;
  if (v is null)
    return Json.emptyArray;
  if (v.type == Json.Type.array)
    return *v;
  if (v.type == Json.Type.string && v.get!string.startsWith("["))
    try
      return parseJsonString(v.get!string);
    catch (Exception)
      throw new AuditValidationException("'" ~ key ~ "' is not a valid list");
  return Json.emptyArray;
}

string[] fieldStrings(Json record, string key) {
  auto v = listOf(record, key);
  string[] result;
  foreach (item; v.get!(Json[]))
    if (item.type == Json.Type.string)
      result ~= item.get!string;
  return result;
}

Json stringsToJson(const string[] values) {
  auto arr = Json.emptyArray;
  foreach (v; values)
    arr ~= Json(v);
  return arr;
}

/// Parse an enum from its member name, falling back to a default.
E fieldEnum(E)(Json record, string key, E defaultValue) {
  auto name = fieldString(record, key);
  foreach (m; EnumMembers!E)
    if (m.to!string == name)
      return m;
  return defaultValue;
}

/// Write the TenantEntity base fields.
Json baseRecord(T)(const ref T entity) {
  auto r = Json.emptyObject;
  r["id"] = entity.id.idText;
  r["tenantId"] = entity.tenantId.idText;
  r["createdBy"] = entity.createdBy.idText;
  r["createdAt"] = timeToText(entity.createdAt);
  r["updatedBy"] = entity.updatedBy.idText;
  r["updatedAt"] = timeToText(entity.updatedAt);
  return r;
}

/// Read the TenantEntity base fields.
void readBase(T)(ref T entity, Json r) {
  alias TId = typeof(entity.id);
  entity.id = toId!TId(fieldString(r, "id"));
  entity.tenantId = toId!TenantId(fieldString(r, "tenantId"));
  entity.createdBy = toId!UserId(fieldString(r, "createdBy"));
  entity.createdAt = fieldTime(r, "createdAt");
  entity.updatedBy = toId!UserId(fieldString(r, "updatedBy"));
  entity.updatedAt = fieldTime(r, "updatedAt");
}

Json attributesToJson(const AuditAttribute[] attributes) {
  auto arr = Json.emptyArray;
  foreach (a; attributes) {
    auto j = Json.emptyObject;
    j["name"] = a.name;
    j["oldValue"] = a.oldValue;
    j["newValue"] = a.newValue;
    arr ~= j;
  }
  return arr;
}

AuditAttribute[] attributesFromJson(Json record, string key) {
  auto v = listOf(record, key);
  AuditAttribute[] result;
  foreach (item; v.get!(Json[]))
    if (item.type == Json.Type.object)
      result ~= AuditAttribute(fieldString(item, "name"), fieldString(item, "oldValue"), fieldString(item, "newValue"));
  return result;
}

Json categoriesToJson(const AuditCategory[] categories) {
  auto arr = Json.emptyArray;
  foreach (c; categories)
    arr ~= Json(c.to!string);
  return arr;
}

AuditCategory[] categoriesFromJson(Json record, string key) {
  return fieldStrings(record, key).map!(s => s.toAuditCategory).array;
}
