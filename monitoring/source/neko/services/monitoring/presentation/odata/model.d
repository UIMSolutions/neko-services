/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// EDM model derived at compile time from the domain structs.
module neko.monitoring.presentation.odata.model;

import std.algorithm : canFind;
import std.conv : to;
import std.traits : FieldNameTuple, OriginalType, isArray, isSomeString;
import std.range : ElementType;
import vibe.data.json;

@safe:

struct EdmProperty {
  string name;
  string type;
  bool nullable = true;
}

/// Fields that never leave the service.
enum string[] hiddenFields = ["passwordHash", "tokenHash", "secret"];

private template isStringId(F) {
  enum isStringId = is(F == struct) && is(typeof(F.init.value) == string) && is(typeof(F.fromString("")) == F);
}

/// EDM primitive type of a D type ("" = not exposed).
template edmTypeOf(F) {
  static if (is(F == enum))
    enum edmTypeOf = is(OriginalType!F == string) ? "Edm.String" : "Edm.Int32";
  else static if (isSomeString!F || isStringId!F)
    enum edmTypeOf = "Edm.String";
  else static if (is(F == bool))
    enum edmTypeOf = "Edm.Boolean";
  else static if (is(F == long) || is(F == ulong) || is(F == size_t))
    enum edmTypeOf = "Edm.Int64";
  else static if (is(F == int) || is(F == uint))
    enum edmTypeOf = "Edm.Int32";
  else static if (is(F == double) || is(F == float))
    enum edmTypeOf = "Edm.Double";
  else static if (isArray!F && !isSomeString!F) {
    enum inner = edmTypeOf!(ElementType!F);
    enum edmTypeOf = inner == "Edm.String" ? "Collection(Edm.String)" : "";
  } else
    enum edmTypeOf = "";
}

/// Exposed properties of `T` (key first).
EdmProperty[] edmProperties(T)(string key) {
  EdmProperty[] props;
  static foreach (name; FieldNameTuple!T) {
    {
      enum type = edmTypeOf!(typeof(__traits(getMember, T, name)));
      static if (type.length > 0)
        if (!hiddenFields.canFind(name)) {
          auto p = EdmProperty(name, type, name != key);
          if (name == key)
            props = p ~ props;
          else
            props ~= p;
        }
    }
  }
  return props;
}

/// Shape a value into an OData entity (only EDM properties; Int64 as string if requested).
Json toEntity(T)(auto ref const T value, const EdmProperty[] props, bool int64AsString) @trusted {
  auto all = serializeToJson(value);
  auto j = Json.emptyObject;
  foreach (p; props) {
    auto v = all[p.name];
    if (v.type == Json.Type.undefined)
      v = Json(null);
    if (int64AsString && p.type == "Edm.Int64" && v.type == Json.Type.int_)
      v = Json(v.get!long.to!string);
    j[p.name] = v;
  }
  return j;
}

///
unittest {
  import neko.monitoring.domain;

  auto props = edmProperties!Metric("id");
  assert(props[0].name == "id" && !props[0].nullable);
  assert(props.canFind(EdmProperty("name", "Edm.String")));
  assert(props.canFind(EdmProperty("value", "Edm.Double")));
  assert(props.canFind(EdmProperty("timestamp", "Edm.Int64")));
  // maps (labels) are not part of the EDM
  foreach (p; props)
    assert(p.name != "labels");

  auto channelProps = edmProperties!NotificationChannel("id");
  foreach (p; channelProps)
    assert(p.name != "secret");
  auto ruleProps = edmProperties!AlertRule("id");
  assert(ruleProps.canFind(EdmProperty("channelIds", "Collection(Edm.String)")));
  assert(edmProperties!MonitoredResource("id").canFind(EdmProperty("tags", "Collection(Edm.String)")));

  Metric m;
  m.id = MetricId("1");
  m.timestamp = 42;
  auto entity = toEntity(m, props, true);
  assert(entity["timestamp"].get!string == "42" && entity["id"].get!string == "1");
}
