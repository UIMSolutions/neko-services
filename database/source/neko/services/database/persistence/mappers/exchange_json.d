/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Tables as JSON:
///   {"format": "hdb-tables", "version": 1, "tables": [
///     {"name": "t", "storage": "MEMORY", "columns": [{"name": "id", "type": "INTEGER"}], "rows": [[1]]}]}
/// Input may leave out `format`, `version`, `storage` and the types, and rows may be objects by column name.
module neko.services.database.persistence.mappers.exchange_json;

import neko.services.database.domain.types.exchange;
import neko.services.database.ports.gateways.exchange_format : IExchangeFormat;
import std.algorithm : canFind, countUntil, map;
import std.array : appender, array;
import std.algorithm : findSplitAfter;
import std.exception : enforce;
import std.format : format;
import std.conv : to;
import vibe.data.json : Json, parseJsonString;

@safe:

enum string exchangeMarker = "hdb-tables";
enum int exchangeVersion = 1;

final class JsonExchangeFormat : IExchangeFormat {
    string name() const { return "json"; }
    string contentType() const { return "application/json; charset=utf-8"; }
    bool manyTables() const { return true; }

    string encode(const ExchangeTable[] tables) {
        auto r = appender!string;
        r ~= "{\n  \"format\": \"" ~ exchangeMarker ~ "\",\n  \"version\": " ~ exchangeVersion.to!string ~ ",\n  \"tables\": [";
        foreach (n, t; tables) {
            r ~= (n ? ",\n    {" : "\n    {") ~ "\"name\": " ~ quoted(t.name) ~ ", \"storage\": " ~ quoted(t.storage) ~ ",\n     \"columns\": [";
            foreach (i, c; t.columns)
                r ~= (i ? ", " : "") ~ "{\"name\": " ~ quoted(c) ~ ", \"type\": " ~ quoted(t.types[i]) ~ "}";
            r ~= "],\n     \"rows\": [";
            foreach (k, row; t.rows) {
                r ~= k ? ",\n       [" : "\n       [";
                foreach (i, cell; row)
                    r ~= (i ? ", " : "") ~ jsonCell(cell, t.types[i]);
                r ~= "]";
            }
            r ~= t.rows.length ? "\n     ]}" : "]}";
        }
        r ~= tables.length ? "\n  ]\n}\n" : "]\n}\n";
        return r[];
    }

    ExchangeTable[] decode(string content) {
        Json root;
        try
            root = parseJsonString(content);
        catch (Exception e) // "file(line): Error: text"
            throw new Exception("JSON: " ~ (e.msg.findSplitAfter("Error: ")[1].length ? e.msg.findSplitAfter("Error: ")[1] : e.msg), e);
        enforce(root.type == Json.Type.object && root["tables"].type == Json.Type.array, "JSON: an object with a list \"tables\" is expected");
        if (root["version"].type == Json.Type.int_)
            enforce(root["version"].get!long <= exchangeVersion, "JSON: unknown version " ~ root["version"].toString);
        ExchangeTable[] result;
        foreach (t; root["tables"].get!(Json[])) {
            enforce(t.type == Json.Type.object && t["name"].type == Json.Type.string, "JSON: each table needs a name");
            ExchangeTable table;
            table.name = t["name"].get!string;
            table.storage = t["storage"].type == Json.Type.string ? t["storage"].get!string : "";
            enforce(t["columns"].type == Json.Type.array, "JSON: table " ~ table.name ~ " needs a list \"columns\"");
            foreach (c; t["columns"].get!(Json[])) {
                if (c.type == Json.Type.string) {
                    table.columns ~= c.get!string;
                    continue;
                }
                enforce(c.type == Json.Type.object && c["name"].type == Json.Type.string, "JSON: each column needs a name");
                table.columns ~= c["name"].get!string;
                if (c["type"].type == Json.Type.string)
                    table.types ~= c["type"].get!string;
            }
            enforce(t["rows"].type == Json.Type.array || t["rows"].type == Json.Type.undefined, "JSON: \"rows\" is not a list");
            if (t["rows"].type == Json.Type.array)
                foreach (row; t["rows"].get!(Json[]))
                    table.rows ~= cells(table, row);
            result ~= table;
        }
        return result;
    }

    private static ExchangeCell[] cells(ref const ExchangeTable t, Json row) {
        if (row.type == Json.Type.array)
            return row.get!(Json[]).map!(v => cell(v)).array;
        enforce(row.type == Json.Type.object, "JSON: a row is a list or an object");
        auto result = new ExchangeCell[t.columns.length];
        result[] = ExchangeCell("", true);
        foreach (name, v; row.get!(Json[string])) {
            auto at = t.columns.countUntil(name);
            enforce(at >= 0, "Table " ~ t.name ~ " has no column " ~ name);
            result[at] = cell(v);
        }
        return result;
    }

    private static ExchangeCell cell(Json v) {
        final switch (v.type) with (Json.Type) {
        case null_:
            return ExchangeCell("", true);
        case string:
            return ExchangeCell(v.get!(.string));
        case bool_:
            return ExchangeCell(v.get!bool ? "true" : "false");
        case int_:
        case bigInt:
            return ExchangeCell(v.toString);
        case float_:
            return ExchangeCell(exact(v.get!double));
        case undefined:
        case array:
        case object:
            throw new Exception("JSON: a value is a text, a number, true, false or null");
        }
    }
}

/// The shortest decimal text that reads back as the same number.
private string exact(double d) {
    foreach (digits; 15 .. 18) {
        auto s = format("%.*g", digits, d);
        if (s.to!double == d)
            return s;
    }
    assert(0);
}

/// Integers and booleans as such, everything else as text: other programs would round large and exact numbers.
private string jsonCell(const ExchangeCell c, string type) {
    if (c.isNull)
        return "null";
    return ["BYTE", "INTEGER", "BOOLEAN"].canFind(type) ? c.text : quoted(c.text);
}

/// A JSON string; also valid as a double-quoted YAML scalar.
package string quoted(string s) {
    auto r = appender!string;
    r ~= '"';
    foreach (char c; s) {
        switch (c) {
        case '"': r ~= `\"`; break;
        case '\\': r ~= `\\`; break;
        case '\n': r ~= `\n`; break;
        case '\r': r ~= `\r`; break;
        case '\t': r ~= `\t`; break;
        default:
            if (c < 0x20 || c == 0x7f)
                r ~= format("\\u%04x", cast(uint) c);
            else
                r ~= c;
        }
    }
    r ~= '"';
    return r[];
}

/// For the tests of all formats.
version (unittest) package ExchangeTable sampleTable() {
    return ExchangeTable("t", "MEMORY", ["id", "note", "ok"], ["INTEGER", "VARCHAR", "BOOLEAN"], [
        [ExchangeCell("1"), ExchangeCell("a \"b\", 'c' \\ \n\tü€😀 "), ExchangeCell("true")],
        [ExchangeCell("9223372036854775807"), ExchangeCell(""), ExchangeCell("", true)],
        [ExchangeCell("", true), ExchangeCell("null"), ExchangeCell("false")],
        [ExchangeCell("-5"), ExchangeCell("", true), ExchangeCell("true")],
        [ExchangeCell("0"), ExchangeCell("=1+1"), ExchangeCell("false")],
    ]);
}

unittest {
    import std.exception : assertThrown;

    auto f = new JsonExchangeFormat;
    assert(f.decode(f.encode([sampleTable])) == [sampleTable]);
    assert(f.decode(f.encode(null)).length == 0);
    auto free = f.decode(`{"tables":[{"name":"x","columns":["a","b"],"rows":[{"b":0.1},[1e3,true]]}]}`);
    assert(free[0].types.length == 0 && free[0].rows[0] == [ExchangeCell("", true), ExchangeCell("0.1")]);
    assert(free[0].rows[1] == [ExchangeCell("1000"), ExchangeCell("true")]);
    foreach (bad; ["", "[]", "{}", `{"tables":[{}]}`, `{"tables":[{"name":"x"}]}`, `{"tables":[{"name":"x","columns":["a"],"rows":[{"z":1}]}]}`,
            `{"tables":[{"name":"x","columns":["a"],"rows":[[[1]]]}]}`, `{"version":2,"tables":[]}`])
        assertThrown(f.decode(bad), bad);
}
