/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entity → row (flat JSON object matching the EDM model), derived from the
/// entity declarations at compile time.
module uim.platform.custom_domain.presentation.odata.serializers;

import std.traits : FieldNameTuple;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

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

/// Attributes holding a std time (long) are rows with an ISO time.
private enum string[] timeAttributes = ["validFrom", "validTo", "activatedAt", "lastValidatedAt"];

/// All attributes of a domain entity; lists also as text ("domains" and "domainsText").
Json entityRow(E)(const E e) @trusted {
  auto j = auditRow(e);
  static foreach (name; FieldNameTuple!E) {
    static if (!["tenantId", "id", "createdBy", "createdAt", "updatedBy", "updatedAt"].canFind(name)) {
      {
        alias M = typeof(__traits(getMember, E, name));
        auto v = __traits(getMember, e, name);
        static if (is(M == enum))
          j[name] = cast(string) v;
        else static if (is(M == long) && timeAttributes.canFind(name))
          j[name] = isoTime(v);
        else static if (is(M == string[])) {
          j[name] = texts(v);
          j[name ~ "Text"] = v.join(", ");
        } else static if (is(M == struct))
          j[name] = v.value; // typed ids
        else
          j[name] = v;
      }
    }
  }
  return j;
}

Json statisticsRow(const CustomDomainStatistics s) {
  auto j = Json.emptyObject;
  j["tenantId"] = s.tenantId.value;
  static foreach (name; FieldNameTuple!CustomDomainStatistics)
    static if (name != "tenantId" && name != "overallHealth")
      j[name] = cast(long) __traits(getMember, s, name);
  j["overallHealth"] = cast(string) s.overallHealth;
  return j;
}

///
unittest {
  assert(isoTime(0).type == Json.Type.null_);
  Certificate c;
  c.id = CertificateId("c");
  c.keyId = PrivateKeyId("k");
  c.activatedDomains = ["a.b", "c.d"];
  c.validTo = SysTime(DateTime(2026, 11, 10, 8, 30, 15), UTC()).stdTime + 1234;
  auto row = entityRow(c);
  assert(row["validTo"].get!string == "2026-11-10T08:30:15Z" && row["keyId"].get!string == "k");
  assert(row["activatedDomainsText"].get!string == "a.b, c.d" && row["status"].get!string == "pending");
}
