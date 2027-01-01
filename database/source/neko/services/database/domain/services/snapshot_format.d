/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The text format of a complete database state, used by backups, replication and uploads. Every line is JSON:
///   header      {"format":"hdb-backup","version":1,"created":...,"label":...,"tables":n,"rows":m}
///   per table   {"table":...,"storage":...,"columns":[...],"rows":k}, then k lines with one row each
///   end         {"sha256":...} over all bytes before it
module neko.services.database.domain.services.snapshot_format;

import neko.services.database.base;
import neko.services.database.domain.enumerations;
import neko.services.database.domain.types;
import neko.services.database.domain.types.value;
import std.ascii : isAlphaNum;
import std.datetime.systime : Clock;
import std.datetime.timezone : UTC;
import std.digest : LetterCase, toHexString;
import std.digest.sha : sha256Of;
import std.exception : enforce;
import std.math : isFinite;
import std.regex : ctRegex, matchFirst;
import std.utf : validate;

@safe:

private string nowInWholeSeconds() {
    auto time = Clock.currTime(UTC());
    time.fracSecs = typeof(time.fracSecs).zero;
    return time.toISOExtString;
}

/// Ein vollständiger Stand im Sicherungsformat, etwa für die Übertragung bei der Replikation.
string encodeSnapshot(string label, TableSnapshot[] tables) {
    return encodeSnapshotAs(label, nowInWholeSeconds(), tables);
}

/// Liest und prüft einen Stand im Sicherungsformat vollständig, inklusive Prüfsumme; wirft bei jedem Fehler.
TableSnapshot[] decodeSnapshot(string content) {
    return decodeSnapshotFile(content).tables;
}

struct SnapshotHeader {
    string label, created;
    long tables, rows;
}

struct DecodedSnapshot {
    SnapshotHeader header;
    TableSnapshot[] tables;
}

SnapshotHeader parseSnapshotHeader(string line) {
    auto j = parseJsonString(line);
    enforce(j["format"].get!string == "hdb-backup", "Not an hdb backup");
    enforce(j["version"].get!long == 1, "Unsupported backup version");
    return SnapshotHeader(j["label"].get!string, j["created"].get!string, j["tables"].get!long, j["rows"].get!long);
}

string encodeSnapshotAs(string label, string created, TableSnapshot[] tables) {
    long rows;
    foreach (t; tables)
        rows += t.rows.length;
    auto header = Json.emptyObject;
    header["format"] = "hdb-backup";
    header["version"] = 1;
    header["created"] = created;
    header["label"] = label;
    header["tables"] = cast(long) tables.length;
    header["rows"] = rows;

    auto out_ = appender!string;
    out_ ~= header.toString ~ "\n";
    foreach (t; tables) {
        auto columns = Json.emptyArray;
        foreach (c; t.columns) {
            auto column = Json.emptyObject;
            column["name"] = c.name;
            column["type"] = typeName(c.type);
            columns ~= column;
        }
        auto meta = Json.emptyObject;
        meta["table"] = t.name;
        meta["storage"] = storageName(t.storage);
        meta["columns"] = columns;
        meta["rows"] = cast(long) t.rows.length;
        out_ ~= meta.toString ~ "\n";
        foreach (row; t.rows)
            out_ ~= "[" ~ row.map!(tableValueJson).join(",") ~ "]\n";
    }
    auto body_ = out_[];
    return body_ ~ `{"sha256":"` ~ checksum(body_) ~ `"}` ~ "\n";
}

/// Wie \w im Kern. Der Tabellenname wird bei File- und Json-Tabellen zum Dateinamen.
private bool isSqlName(string name) {
    return !matchFirst(name, ctRegex!(`^\w+$`)).empty;
}

private string checksum(string content) {
    return sha256Of(content).toHexString!(LetterCase.lower).idup;
}

/// Liest eine Sicherung vollständig; alles, was nicht passt, ist ein Fehler.
DecodedSnapshot decodeSnapshotFile(string content) {
    try {
        validate(content);
        enforce(content.length > 1 && content[$ - 1] == '\n', "file is truncated");
        immutable lastLine = content[0 .. $ - 1].lastIndexOf('\n');
        enforce(lastLine > 0, "file is truncated");
        auto body_ = content[0 .. lastLine + 1];
        enforce(parseJsonString(content[lastLine + 1 .. $])["sha256"].get!string == checksum(body_), "checksum does not match");

        auto lines = body_.split("\n");
        auto header = parseSnapshotHeader(lines[0]);
        TableSnapshot[] tables;
        long rows;
        size_t i = 1;
        while (i < lines.length - 1) {
            auto meta = parseJsonString(lines[i++]);
            TableSnapshot t;
            t.name = meta["table"].get!string;
            enforce(isSqlName(t.name), "invalid table name");
            t.storage = parseStorage(meta["storage"].get!string);
            foreach (c; meta["columns"].byValue) {
                t.columns ~= ColumnDef(c["name"].get!string, parseTypeName(c["type"].get!string));
                enforce(isSqlName(t.columns[$ - 1].name), "invalid column name");
            }
            immutable count = meta["rows"].get!long;
            enforce(count >= 0 && i + count <= lines.length - 1, "row count does not match");
            foreach (n; 0 .. count) {
                auto line = parseJsonString(lines[i++]);
                enforce(line.length == t.columns.length, "row has the wrong number of values");
                Value[] row;
                foreach (c, d; t.columns) {
                    auto value = tableValueFromJson(d.type, line[c]);
                    if (auto number = value.peek!double)
                        enforce(isFinite(*number), "value is not a finite number");
                    row ~= value;
                }
                t.rows ~= row;
            }
            rows += count;
            tables ~= t;
        }
        enforce(tables.length == header.tables && rows == header.rows, "header does not match the content");
        return DecodedSnapshot(header, tables);
    } catch (Exception e)
        throw new Exception("Invalid backup: " ~ e.msg);
}

/// JSON-Text eines Werts mit exakten Zahlen.
string tableValueJson(Value v) {
    if (isNull(v))
        return "null";
    if (auto s = v.peek!string)
        return Json(*s).toString;
    if (auto e = v.peek!Exact)
        return Json(e.text).toString; // als Zahl verlöre Edm.Decimal beim Lesen Stellen
    return valueText(v);
}

Value tableValueFromJson(ColumnType type, Json j) {
    if (j.isNull)
        return nullValue;
    
    switch (type) {
    case ColumnType.integer:
        return Value(j.get!long);
    case ColumnType.decimal:
        return Value(j.to!double);
    case ColumnType.text:
        return Value(j.get!string);
    case ColumnType.boolean:
        return Value(j.get!bool);
    case ColumnType.byte_:
    case ColumnType.sbyte:
    case ColumnType.int16:
    case ColumnType.int32:
        return valueFromInput(type, j.get!long.to!string);
    case ColumnType.single:
        return valueFromInput(type, exactText(j.to!double));
    default:
        return valueFromInput(type, j.get!string); // Backups kommen auch von außen: nur gültige Werte übernehmen
    }
}
