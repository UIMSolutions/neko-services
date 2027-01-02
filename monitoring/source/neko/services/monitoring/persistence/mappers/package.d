/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Converts aggregates to / from their JSON snapshot representation.
///
/// Aggregates are plain structs with string enums and string-serializable ids,
/// so vibe.d's serializer produces a stable, readable record format.
module neko.monitoring.persistence.mappers;

import vibe.data.json : Json, deserializeJson, parseJsonString, serializeToJson, serializeToJsonString;

@safe:

string toSnapshot(T)(T[] values) {
  return serializeToJsonString(values);
}

T[] fromSnapshot(T)(string content) {
  if (content.length == 0)
    return null;
  return deserializeJson!(T[])(parseJsonString(content));
}

///
unittest {
  import neko.monitoring.domain;

  Metric m;
  m.id = MetricId("1");
  m.unit = MetricUnit.percent;
  m.value = 42.5;
  m.labels = ["k": "v"];
  auto text = toSnapshot([m]);
  assert(text.length > 0);
  auto back = fromSnapshot!Metric(text);
  assert(back.length == 1 && back[0].id.value == "1" && back[0].unit == MetricUnit.percent);
  assert(back[0].value == 42.5 && back[0].labels["k"] == "v");
}
