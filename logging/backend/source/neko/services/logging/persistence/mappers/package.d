/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Converts aggregates to / from their JSON snapshot representation.
///
/// Aggregates are plain structs with string enums and string-serializable ids,
/// so vibe.d's serializer produces a stable, readable record format.
module neko.services.logging.persistence.mappers;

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
  import neko.services.logging.domain;

  LogEntry e;
  e.id = LogEntryId("1");
  e.level = LogLevel.warning;
  e.attributes = ["k": "v"];
  auto text = toSnapshot([e]);
  assert(text.length > 0);
  auto back = fromSnapshot!LogEntry(text);
  assert(back.length == 1 && back[0].id.value == "1" && back[0].level == LogLevel.warning);
  assert(back[0].attributes["k"] == "v");
}
