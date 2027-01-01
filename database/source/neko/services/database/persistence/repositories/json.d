/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.database.persistence.repositories.json;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;
import std.array : appender;
import std.conv : to;
import std.exception : enforce;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Tabellen als lesbare JSON-Dateien (<name>.json):
///   {"name": "t", "columns": [{"name": "id", "type": "INTEGER"}], "rows": [[1, "a", null]]}
/// Zahlen schreibt exactText: Json.toString hat nur 16 Stellen und würde manche double verändern.
final class JsonTableRepository : TextTableRepository {
    this(string directory, IBlobStore blobs = null) {
        super(directory, "json", blobs);
        loadAll();
    }

    protected override string encode(ColumnTable t) {
        auto out_ = appender!string;
        out_ ~= `{"name": ` ~ Json(t.name).toString ~ `, "columns": [`;
        foreach (i, d; t.defs) {
            if (i)
                out_ ~= ", ";
            out_ ~= `{"name": ` ~ Json(d.name).toString ~ `, "type": "` ~ typeName(d.type) ~ `"}`;
        }
        out_ ~= "],\n" ~ `"rows": [`;
        bool first = true;
        foreach (row; t.liveRows()) {
            out_ ~= first ? "\n[" : ",\n[";
            first = false;
            foreach (c; 0 .. t.defs.length) {
                if (c)
                    out_ ~= ", ";
                out_ ~= tableValueJson(t.value(c, row));
            }
            out_ ~= "]";
        }
        out_ ~= "\n]}\n";
        return out_[];
    }

    protected override ColumnTable decode(string content) {
        auto document = parseJsonString(content);
        ColumnDef[] defs;
        foreach (c; document["columns"].byValue)
            defs ~= ColumnDef(c["name"].get!string, parseTypeName(c["type"].get!string));
        auto name = document["name"].get!string;
        auto table = new ColumnTable(name, defs, TableStorage.json);
        foreach (r; document["rows"].byValue) {
            enforce(r.length == defs.length, "Invalid row in table " ~ name);
            Value[] row;
            foreach (i, d; defs)
                row ~= tableValueFromJson(d.type, r[i]);
            table.insert(row);
        }
        return table;
    }
}
