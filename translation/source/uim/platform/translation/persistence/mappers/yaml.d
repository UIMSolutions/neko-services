/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Exports as YAML, with the members of the JSON format.
///
/// Values are read as texts and get their type from the attribute, never from
/// their look: an unquoted 10.0.0.1, 1.20 or "no" stays what it is.
module uim.platform.translation.persistence.mappers.yaml;

static import dyaml.parser;
static import dyaml.reader;
static import dyaml.scanner;
import dyaml : Loader, Node, NodeID, NodeType, Resolver;
import std.regex : regex;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Most nodes of a text: aliases could repeat parts without limit.
private enum size_t maxYamlNodes = 500_000;

/// Deepest nesting: document, resources, rows, a row, translations, one of them.
private enum size_t maxYamlDepth = 8;

/// The loader of dyaml builds its nodes recursively, so a deeply nested text
/// would exhaust the stack. Its parser does not, but it is not public.
private void requireYamlDepth(string text) @trusted {
  alias Parser = __traits(getMember, dyaml.parser, "Parser");
  alias Reader = __traits(getMember, dyaml.reader, "Reader");
  alias Scanner = __traits(getMember, dyaml.scanner, "Scanner");
  size_t depth;
  for (auto p = new Parser(Scanner(Reader(cast(ubyte[]) text.dup))); !p.empty; p.popFront()) {
    alias Id = typeof(p.front.id);
    if (p.front.id == Id.sequenceStart || p.front.id == Id.mappingStart)
      enforce(++depth <= maxYamlDepth);
    else if (p.front.id == Id.sequenceEnd || p.front.id == Id.mappingEnd)
      depth--;
  }
}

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
          o ~= (i == 0 ? "    - " : "      ") ~ name ~ ": ".chomp(row.valueOf(name).rows.length ? " " : "") ~ valueText(row.valueOf(name)) ~ "\n";
    }
    return o[];
  }

  ExchangeDocument decode(string text, string resource) @trusted {
    Node root;
    try {
      requireYamlDepth(text);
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
        table.rows ~= rowOf(r, nodes, false);
      }
      d.tables ~= table;
    }
    return d;
  }

  private static ExchangeRow rowOf(ref Node n, ref size_t nodes, bool nested) @trusted {
    ExchangeRow row;
    foreach (ref Node attribute, ref Node value; n) {
      if (++nodes > maxYamlNodes)
        throw exchangeFormatError;
      row[scalar(attribute)] = valueOfNode(value, nodes, nested);
    }
    return row;
  }

  private static ExchangeValue valueOfNode(ref Node n, ref size_t nodes, bool nested) @trusted {
    if (n.nodeID == NodeID.sequence) {
      if (!nested && n.length && n[0].nodeID == NodeID.mapping) {
        ExchangeRow[] rows;
        foreach (ref Node e; n) {
          if (e.nodeID != NodeID.mapping)
            throw exchangeFormatError;
          rows ~= rowOf(e, nodes, true);
        }
        return ExchangeValue.of(rows);
      }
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
    case ValueKind.rows:
      return v.rows.length ? v.rows.map!(r => "\n        - {" ~ r.keys.sort.map!(name => name ~ ": " ~ flowText(r.valueOf(name))).join(", ") ~ "}").join
        : "[]";
    }
  }

  private static string flowText(const ExchangeValue v) {
    return v.kind == ValueKind.text ? quoted(v.text) : valueText(v);
  }

  /// Texts of several lines that a literal block keeps unchanged.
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
    "id": ExchangeValue.of("d1"), "value": ExchangeValue.of("1.20"), "maxLength": ExchangeValue.of(300L),
    "lines": ExchangeValue.of("Dear customer,\n  - one\n\nRegards\n"), "text": ExchangeValue.of("a \"b\" \\ é日\t\n\u2028 # : -"),
    "on": ExchangeValue.of(true), "names": ExchangeValue.of(["a, b", "no"]),
    "translations": ExchangeValue.of([["language": ExchangeValue.of("de"), "text": ExchangeValue.of("Zwei\nZeilen: \"}"),
        "reviewed": ExchangeValue.of(false)]]), "none": ExchangeValue.init, "empty": ExchangeValue.of("")
  ];
  auto columns = row.keys.sort.array;
  auto text = f.encode(ExchangeDocument("t: 1", 0, [ExchangeTable("texts", columns, [row, row]), ExchangeTable("projects")]));
  auto d = f.decode(text, "");
  assert(d.tenant == "t: 1" && d.tables.length == 2 && d.tables[0].rows.length == 2, text);
  foreach (name; columns)
    assert(d.tables[0].rows[1].valueOf(name).asText == row[name].asText, name ~ "\n" ~ text);
  assert(d.tables[0].rows[0].valueOf("none").kind == ValueKind.missing && d.tables[0].rows[0].valueOf("empty").kind == ValueKind.text);
  auto nested = d.tables[0].rows[0]["translations"].rows;
  assert(nested.length == 1 && nested[0]["text"].text == "Zwei\nZeilen: \"}" && nested[0]["reviewed"].text == "false");

  // written by hand: nothing is guessed
  auto head = "format: uim-translation-export\nresources:\n  texts:\n";
  auto r = f.decode(head ~ "    - {id: x, value: 10.0.0.1, context: no, name: 0300, ver: 1.20}\n", "").tables[0].rows[0];
  assert(r["value"].text == "10.0.0.1" && r["context"].text == "no" && r["name"].text == "0300" && r["ver"].text == "1.20");
  foreach (wrong; ["", "a: [", "- x", "format: x", "format: uim-translation-export\nresources:\n  users: []", head ~ "    - x",
      head ~ "    - {a: {b: c}}",
      "- ".replicate(100_000) ~ "x", head ~ "    - {a: " ~ "[".replicate(100_000)])
    assert(failsWith(TranslationErrorKind.invalid, () { f.decode(wrong, ""); }), wrong);
}
