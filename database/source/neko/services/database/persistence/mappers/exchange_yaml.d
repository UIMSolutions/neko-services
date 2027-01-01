/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Tables as YAML, with the same structure as the JSON form. Scalars stay text until the column type is known, so
/// `007`, `1.10` and dates survive. NULL is a plain `null` or `~`; the text null needs quotes.
module neko.services.database.persistence.mappers.exchange_yaml;

import dyaml : Loader, Node, NodeID, NodeType, Resolver;
import neko.services.database.domain.types.exchange;
import neko.services.database.persistence.mappers.exchange_json : exchangeMarker, exchangeVersion, quoted;
import neko.services.database.ports.gateways.exchange_format : IExchangeFormat;
import std.algorithm : canFind, countUntil;
import std.array : appender;
import std.conv : to;
import std.exception : enforce;
import std.regex : regex;

@safe:

final class YamlExchangeFormat : IExchangeFormat {
    string name() const { return "yaml"; }
    string contentType() const { return "application/yaml; charset=utf-8"; }
    bool manyTables() const { return true; }

    string encode(const ExchangeTable[] tables) {
        auto r = appender!string;
        r ~= "format: " ~ exchangeMarker ~ "\nversion: " ~ exchangeVersion.to!string ~ "\ntables:" ~ (tables.length ? "\n" : " []\n");
        foreach (t; tables) {
            r ~= "  - name: " ~ quoted(t.name) ~ "\n    storage: " ~ quoted(t.storage) ~ "\n    columns:\n";
            foreach (i, c; t.columns)
                r ~= "      - {name: " ~ quoted(c) ~ ", type: " ~ quoted(t.types[i]) ~ "}\n";
            r ~= t.rows.length ? "    rows:\n" : "    rows: []\n";
            foreach (row; t.rows) {
                r ~= "      - [";
                foreach (i, cell; row)
                    r ~= (i ? ", " : "") ~ (cell.isNull ? "null" : ["BYTE", "INTEGER", "BOOLEAN"].canFind(t.types[i])
                            ? cell.text : quoted(cell.text));
                r ~= "]\n";
            }
        }
        return r[];
    }

    ExchangeTable[] decode(string content) {
        auto loader = Loader.fromString(content);
        loader.resolver = Resolver.init; // no numbers, booleans and dates: only null is special
        loader.resolver.addImplicitResolver("tag:yaml.org,2002:null", regex(`^(?:~|null|Null|NULL|)$`), "~nN\0");
        auto root = loader.load();
        enforce(root.nodeID == NodeID.mapping, "YAML: a mapping with a list \"tables\" is expected");
        auto list = child(root, "tables");
        enforce(list.nodeID == NodeID.sequence, "YAML: a mapping with a list \"tables\" is expected");
        size_t cells; // aliases can turn a short text into a huge table: every real cell takes at least one character
        ExchangeTable[] result;
        foreach (Node t; list.sequence) {
            enforce(t.nodeID == NodeID.mapping, "YAML: each table needs a name");
            ExchangeTable table;
            table.name = text(child(t, "name"), "YAML: each table needs a name");
            if (t.containsKey("storage"))
                table.storage = text(child(t, "storage"), "YAML: storage is a text");
            auto columns = child(t, "columns");
            enforce(columns.nodeID == NodeID.sequence, "YAML: table " ~ table.name ~ " needs a list \"columns\"");
            foreach (Node c; columns.sequence) {
                if (c.nodeID == NodeID.scalar) {
                    table.columns ~= text(c, "YAML: each column needs a name");
                    continue;
                }
                enforce(c.nodeID == NodeID.mapping, "YAML: each column needs a name");
                table.columns ~= text(child(c, "name"), "YAML: each column needs a name");
                if (c.containsKey("type"))
                    table.types ~= text(child(c, "type"), "YAML: type is a text");
            }
            if (t.containsKey("rows")) {
                auto rows = child(t, "rows");
                enforce(rows.nodeID == NodeID.sequence, "YAML: \"rows\" is not a list");
                foreach (Node row; rows.sequence) {
                    ExchangeCell[] values;
                    if (row.nodeID == NodeID.sequence) {
                        foreach (Node v; row.sequence)
                            values ~= cell(v);
                    } else {
                        enforce(row.nodeID == NodeID.mapping, "YAML: a row is a list or a mapping");
                        values = new ExchangeCell[table.columns.length];
                        values[] = ExchangeCell("", true);
                        foreach (pair; row.mapping) {
                            auto column = text(pair.key, "YAML: a column name is a text");
                            auto at = table.columns.countUntil(column);
                            enforce(at >= 0, "Table " ~ table.name ~ " has no column " ~ column);
                            values[at] = cell(pair.value);
                        }
                    }
                    cells += values.length + 1;
                    enforce(cells <= content.length, "YAML: too many repetitions by aliases");
                    table.rows ~= values;
                }
            }
            result ~= table;
        }
        return result;
    }
}

private Node child(Node parent, string key) {
    enforce(parent.containsKey(key), "YAML: \"" ~ key ~ "\" is missing");
    return parent[key];
}

private string text(Node n, string message) {
    enforce(n.nodeID == NodeID.scalar && n.type == NodeType.string, message);
    return n.get!string;
}

private ExchangeCell cell(Node n) {
    enforce(n.nodeID == NodeID.scalar, "YAML: a value is a text, a number, true, false or null");
    return n.type == NodeType.null_ ? ExchangeCell("", true) : ExchangeCell(n.get!string);
}

unittest {
    import neko.services.database.persistence.mappers.exchange_json : sampleTable;
    import std.exception : assertThrown;

    auto f = new YamlExchangeFormat;
    assert(f.decode(f.encode([sampleTable])) == [sampleTable]);
    assert(f.decode(f.encode(null)).length == 0);
    auto free = f.decode("tables:\n- name: x\n  columns: [a, b]\n  rows:\n  - [007, 2026-11-06]\n  - {b: 1.10}\n  - ['null', ~]\n  - [true, null]\n");
    assert(free[0].rows[0] == [ExchangeCell("007"), ExchangeCell("2026-11-06")]);
    assert(free[0].rows[1] == [ExchangeCell("", true), ExchangeCell("1.10")]);
    assert(free[0].rows[2] == [ExchangeCell("null"), ExchangeCell("", true)]);
    assert(free[0].rows[3] == [ExchangeCell("true"), ExchangeCell("", true)]);
    foreach (bad; ["- 1", "a: 1", "tables: 3", "tables: [{}]", "tables: [{name: x}]", "tables: [{name: x, columns: [a], rows: [[[1]]]}]",
            "tables: [", "tables:\n- name: x\n  columns: [a]\n  rows: &r\n  - &z [" ~ "aaaaaa,".repeated(50) ~ "1]\n" ~ "  - *z\n".repeated(900)])
        assertThrown!Exception(f.decode(bad), bad);
}

version (unittest) private string repeated(string s, size_t n) {
    import std.array : replicate;

    return s.replicate(n);
}
