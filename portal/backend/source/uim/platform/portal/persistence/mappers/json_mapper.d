/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Converts entities to and from their JSON records.
module uim.platform.portal.persistence.mappers.json_mapper;

import vibe.data.json : Json, serializeToJson, deserializeJson;

@safe:

Json toRecord(T)(const T entity) {
  return serializeToJson(entity);
}

T fromRecord(T)(Json record) {
  return deserializeJson!T(record);
}

///
unittest {
  import uim.platform.portal.domain;

  auto r = Role(RoleId("x"), "X", "d", [Right.sitesRead]);
  auto j = toRecord(r);
  assert(j["id"].get!string == "x");
  assert(j["rights"][0].get!string == "sites.read");
  assert(fromRecord!Role(j) == r);
}
