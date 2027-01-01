/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Tolerant readers for stored JSON records.
module uim.platform.custom_domain.support.json;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

string textField(Json d, string key) {
  return key in d && d[key].type == Json.Type.string ? d[key].get!string : "";
}

bool boolField(Json d, string key, bool fallback = false) {
  return key in d && d[key].type == Json.Type.bool_ ? d[key].get!bool : fallback;
}

long longField(Json d, string key, long fallback = 0) {
  if (key !in d)
    return fallback;
  auto v = d[key];
  if (v.type == Json.Type.int_)
    return v.get!long;
  if (v.type == Json.Type.float_)
    return cast(long) v.get!double;
  return fallback;
}

string[] textsField(Json d, string key) @trusted {
  string[] values;
  if (key in d && d[key].type == Json.Type.array)
    foreach (v; d[key])
      if (v.type == Json.Type.string)
        values ~= v.get!string;
  return values;
}

Json textsJson(const string[] values) {
  auto a = Json.emptyArray;
  foreach (v; values)
    a ~= Json(v);
  return a;
}
