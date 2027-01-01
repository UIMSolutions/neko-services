/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Exports as YAML, with the members of the JSON format.
///
/// Values are read as texts and get their type from the attribute, never from
/// their look: an unquoted 10.0.0.1, 1.20 or "no" stays what it is.
module uim.platform.custom_domain.persistence.mappers.yaml;

import dyaml : Loader, Node, NodeID, NodeType, Resolver;
import std.regex : regex;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Most nodes of a text: aliases could repeat parts without limit.
private enum size_t maxYamlNodes = 500_000;

class YamlExchangeFormat : IExchangeFormat {
  DataFormat format() const {
    return DataFormat.yaml;
  }

  string encode(const ExchangeDocument d) {
    auto o = appender!string;
    o ~= "format: " ~ exportFormatName ~ "\nversion: 1\ncreatedAt: " ~ quoted(isoTimeText(d.createdAt)) ~ "\ntenant: " ~ quoted(d.tenant)
      ~ "\nresources:" ~ (d.tables.length ? "\n" : " {}\n");
    foreach (table; d.tables) {
      o ~= "  " ~ table.resource ~ ":" ~ (table.rows.length ? "\n" : " []\n");
      foreach (row; table.rows)
        foreach (i, name; table.columns)
          o ~= (i == 0 ? "    - " : "      ") ~ name ~ ": " ~ valueText(row.valueOf(name)) ~ "\n";
    }
    return o[];
  }

  ExchangeDocument decode(string text, string resource) @trusted {
    Node root;
    try {
      auto loader = Loader.fromString(text);
      Resolver resolver; // without the default types
      resolver.addImplicitResolver("tag:yaml.org,2002:null", regex(`^(?:~|null|)$`), "~n\0");
      loader.resolver = resolver;
      root = loader.load();
    } catch (Exception)
      throw exchangeFormatError;
    size_t nodes;
    ExchangeDocument d;
    if (root.nodeID != NodeID.mapping || scalarOf(root, "format") != exportFormatName)
      throw exchangeFormatError;
    d.tenant = scalarOf(root, "tenant");
    if (!root.containsKey("resources") || root["resources"].nodeID != NodeID.mapping)
      throw exchangeFormatError;
    foreach (ref Node key, ref Node list; root["resources"]) {
      auto name = scalar(key);
      if (!exchangedResources.canFind(name) || list.nodeID != NodeID.sequence)
        throw exchangeFormatError;
      auto table = ExchangeTable(name);
      foreach (ref Node r; list) {
        if (r.nodeID != NodeID.mapping)
          throw exchangeFormatError;
        ExchangeRow row;
        foreach (ref Node attribute, ref Node value; r) {
          if (++nodes > maxYamlNodes)
            throw exchangeFormatError;
          row[scalar(attribute)] = valueOfNode(value, nodes);
        }
        table.rows ~= row;
      }
      d.tables ~= table;
    }
    return d;
  }

  private static ExchangeValue valueOfNode(ref Node n, ref size_t nodes) @trusted {
    if (n.nodeID == NodeID.sequence) {
      string[] list;
      foreach (ref Node e; n) {
        if (++nodes > maxYamlNodes)
          throw exchangeFormatError;
        list ~= scalar(e);
      }
      return ExchangeValue.of(list);
    }
    return n.type == NodeType.null_ ? ExchangeValue.init : ExchangeValue.of(scalar(n));
  }

  private static string scalar(ref Node n) @trusted {
    if (n.nodeID != NodeID.scalar)
      throw exchangeFormatError;
    return n.as!string;
  }

  private static string scalarOf(ref Node n, string key) @trusted {
    return n.containsKey(key) ? scalar(n[key]) : "";
  }

  private static string valueText(const ExchangeValue v) {
    final switch (v.kind) {
    case ValueKind.missing:
      return "null";
    case ValueKind.number, ValueKind.flag:
      return v.text;
    case ValueKind.text:
      return isBlock(v.text) ? blockText(v.text) : quoted(v.text);
    case ValueKind.list:
      return "[" ~ v.list.map!(e => quoted(e)).join(", ") ~ "]";
    }
  }

  /// Texts of several lines that a literal block keeps unchanged (PEM).
  private static bool isBlock(string text) {
    return text.canFind('\n') && text[0] != ' ' && text[0] != '\n' && !text.endsWith("\n\n") && text.all!(c => c == '\n' || (c >= ' ' && c < 127));
  }

  private static string blockText(string text) {
    auto end = text.endsWith("\n");
    return (end ? "|\n" : "|-\n") ~ (end ? text[0 .. $ - 1] : text).splitter('\n').map!(l => l.length ? "        " ~ l : l).join("\n");
  }

  private static string quoted(string text) {
    auto o = appender!string;
    o ~= '"';
    foreach (dchar c; text) {
      if (c == '"' || c == '\\') {
        o ~= '\\';
        o ~= c;
      } else if (c == '\n')
        o ~= "\\n";
      else if (c < ' ' || (c >= 0x7F && c < 0xA0) || c == 0x2028 || c == 0x2029 || c == 0xFEFF)
        o ~= "\\u" ~ (cast(uint) c).to!string(16).rightJustify(4, '0');
      else
        o ~= c;
    }
    o ~= '"';
    return o[];
  }
}

///
unittest {
  auto f = new YamlExchangeFormat;
  ExchangeRow row = [
    "id": ExchangeValue.of("d1"), "value": ExchangeValue.of("10.0.0.1"), "ttl": ExchangeValue.of(300L),
    "pem": ExchangeValue.of("-----BEGIN X-----\nab==\n-----END X-----\n"), "text": ExchangeValue.of("a \"b\" \\ é日\t\n\u2028 # : -"),
    "on": ExchangeValue.of(true), "names": ExchangeValue.of(["a, b", "no"]), "none": ExchangeValue.init, "empty": ExchangeValue.of("")
  ];
  auto columns = row.keys.sort.array;
  auto text = f.encode(ExchangeDocument("t: 1", 0, [ExchangeTable("dns-records", columns, [row, row]), ExchangeTable("domains")]));
  auto d = f.decode(text, "");
  assert(d.tenant == "t: 1" && d.tables.length == 2 && d.tables[0].rows.length == 2, text);
  foreach (name; columns)
    assert(d.tables[0].rows[1].valueOf(name).asText == row[name].asText, name ~ "\n" ~ text);
  assert(d.tables[0].rows[0].valueOf("none").kind == ValueKind.missing && d.tables[0].rows[0].valueOf("empty").kind == ValueKind.text);

  // written by hand: nothing is guessed
  auto head = "format: uim-custom-domain-export\nresources:\n  dns-records:\n";
  auto r = f.decode(head ~ "    - {id: x, value: 10.0.0.1, hostname: no, ttl: 0300, ver: 1.20}\n", "").tables[0].rows[0];
  assert(r["value"].text == "10.0.0.1" && r["hostname"].text == "no" && r["ttl"].text == "0300" && r["ver"].text == "1.20");
  foreach (wrong; ["", "a: [", "- x", "format: x", "format: uim-custom-domain-export\nresources:\n  users: []", head ~ "    - x",
      head ~ "    - {a: {b: c}}"])
    assert(failsWith(CustomDomainErrorKind.invalid, () { f.decode(wrong, ""); }), wrong);
}
