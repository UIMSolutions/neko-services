/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.formats.yaml_format;

import dyaml : dumper, Loader, Node, NodeID;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

class YamlRecordFormat : IRecordFormat {
  string name() {
    return "yaml";
  }

  string mimeType() {
    return "application/yaml";
  }

  string write(Json[] records) @trusted {
    import std.array : appender;

    auto text = appender!string;
    dumper().dump(text, toNode(Json(records)));
    return text.data;
  }

  Json[] read(string text) @trusted {
    Json json;
    try
      json = toJson(Loader.fromString(text).load(), 0);
    catch (Exception e)
      throw new AuditValidationException("This is not valid YAML: " ~ e.msg);
    if (json.type != Json.Type.array)
      throw new AuditValidationException("The YAML must be a list of records");
    return json.get!(Json[]);
  }

  private static Node toNode(Json json) @trusted {
    switch (json.type) {
    case Json.Type.object:
      string[] keys;
      Node[] values;
      foreach (string k, Json v; json.byKeyValue) {
        keys ~= k;
        values ~= toNode(v);
      }
      return Node(keys, values);
    case Json.Type.array:
      Node[] items;
      foreach (Json v; json.byValue)
        items ~= toNode(v);
      return Node(items);
    case Json.Type.string:
      return Node(json.get!string);
    case Json.Type.int_:
      return Node(json.get!long);
    case Json.Type.float_:
      return Node(json.get!double);
    case Json.Type.bool_:
      return Node(json.get!bool);
    default:
      return Node("");
    }
  }

  private static Json toJson(Node node, int depth) @trusted {
    import std.datetime.systime : SysTime;

    if (depth > 20) // aliases can nest without end
      throw new AuditValidationException("nested too deeply");
    if (node.nodeID == NodeID.sequence) {
      auto list = Json.emptyArray;
      foreach (Node item; node)
        list ~= toJson(item, depth + 1);
      return list;
    }
    if (node.nodeID == NodeID.mapping) {
      auto object = Json.emptyObject;
      foreach (string key, Node value; node)
        object[key] = toJson(value, depth + 1);
      return object;
    }
    if (node.tag == "tag:yaml.org,2002:timestamp")
      return Json(timeToText(node.as!SysTime));
    if (node.tag == "tag:yaml.org,2002:int")
      return Json(node.as!long);
    if (node.tag == "tag:yaml.org,2002:bool")
      return Json(node.as!bool);
    if (node.tag == "tag:yaml.org,2002:float")
      return Json(node.as!double);
    if (node.tag == "tag:yaml.org,2002:null")
      return Json("");
    return Json(node.as!string);
  }
}
