/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entity or result → row (JSON object matching the EDM model), derived from
/// the declarations at compile time.
module uim.platform.translation.presentation.odata.serializers;

import std.traits : FieldNameTuple;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// ISO 8601 (seconds precision, UTC) or null for 0.
Json isoTime(long stdTime) @trusted {
  if (stdTime <= 0)
    return Json(null);
  return Json(SysTime(stdTime - stdTime % 10_000_000, UTC()).toISOExtString);
}

Json auditRow(E)(const E e) {
  auto j = Json.emptyObject;
  j["id"] = e.id.value;
  j["tenantId"] = e.tenantId.value;
  j["createdAt"] = isoTime(e.createdAt);
  j["createdBy"] = e.createdBy.value;
  j["updatedAt"] = isoTime(e.updatedAt);
  j["updatedBy"] = e.updatedBy.value;
  return j;
}

Json texts(const string[] values) {
  auto a = Json.emptyArray;
  foreach (v; values)
    a ~= Json(v);
  return a;
}

private Json valueOf(string name, M)(const M v) @trusted {
  static if (is(M == enum))
    return Json(cast(string) v);
  else static if (is(M == long) && timeAttributes.canFind(name))
    return isoTime(v);
  else static if (is(M == string[]))
    return texts(v);
  else static if (isRecordList!M)
    return Json(v.map!(item => recordRow(item)).array);
  else static if (is(M == struct))
    return Json(v.value); // typed ids
  else static if (is(M == size_t))
    return Json(cast(long) v);
  else
    return Json(v);
}

/// A result or value object.
Json recordRow(T)(const T value) {
  auto j = Json.emptyObject;
  static foreach (name; FieldNameTuple!T)
    j[name] = valueOf!(name, typeof(__traits(getMember, T, name)))(__traits(getMember, value, name));
  return j;
}

/// A domain entity; lists of texts also as one text ("targetLanguages" and "targetLanguagesText").
Json entityRow(E)(const E e) @trusted {
  auto j = auditRow(e);
  static foreach (name; FieldNameTuple!E)
    static if (!auditAttributes.canFind(name)) {
      j[name] = valueOf!(name, typeof(__traits(getMember, E, name)))(__traits(getMember, e, name));
      static if (is(typeof(__traits(getMember, E, name)) == string[]))
        j[name ~ "Text"] = __traits(getMember, e, name).join(", ");
    }
  return j;
}

///
unittest {
  assert(isoTime(0).type == Json.Type.null_);
  ProjectText t;
  t.id = ProjectTextId("t");
  t.projectId = TranslationProjectId("p");
  t.translations = [TextTranslation("de", "Sichern", TranslationProvider.llm, 90, 1, true,
      SysTime(DateTime(2026, 11, 10, 8, 30, 15), UTC()).stdTime + 1234)];
  auto row = entityRow(t);
  assert(row["projectId"].get!string == "p" && row["status"].get!string == "untranslated");
  assert(row["translations"][0]["translatedAt"].get!string == "2026-11-10T08:30:15Z");
  TranslationProject p;
  p.targetLanguages = ["de", "fr"];
  assert(entityRow(p)["targetLanguagesText"].get!string == "de, fr" && entityRow(p)["lastTranslatedAt"].type == Json.Type.null_);
}
