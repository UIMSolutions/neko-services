/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Builds the SQL statements that forms, REST and OData need. Names are checked and values are quoted here, so no input
/// reaches a statement as it came.
module neko.services.database.domain.services.sql_text;

import neko.services.database.base;
import neko.services.database.domain.enumerations;
import neko.services.database.domain.types;
import neko.services.database.domain.types.value;
import std.ascii : isWordDigit = isDigit, isWordAlpha = isAlpha;
import std.exception : enforce;

@safe:

/// A name that the SQL core takes as a table or column.
bool isSqlIdentifier(string s) {
    return s.length > 0 && s.length <= 128 && s.all!(c => c < 128 && (isWordAlpha(c) || isWordDigit(c) || c == '_'));
}

/// The name the forms use for the same rule.
alias isIdentifier = isSqlIdentifier;

/// SELECT für die Tabellenansicht; limit 0 liest alle Zeilen (CSV-Export).
string selectSql(string table, string where, string sort, bool desc, size_t limit, size_t offset) {
    auto s = "SELECT * FROM " ~ table;
    if (where.length)
        s ~= " WHERE " ~ where;
    if (sort.length)
        s ~= " ORDER BY " ~ sort ~ (desc ? " DESC" : " ASC");
    if (limit)
        s ~= " LIMIT " ~ limit.to!string ~ " OFFSET " ~ offset.to!string;
    return s;
}

string createTableSql(string name, const(string)[] columns, const(string)[] types, string storage = "") {
    enforce(isIdentifier(name), "Invalid table name: " ~ name);
    enforce(columns.length == types.length, "Column names and types do not match");
    string[] seen, defs;
    foreach (i, raw; columns) {
        auto column = raw.strip;
        if (column.length == 0)
            continue; // leere Zeile im Formular
        enforce(isIdentifier(column), "Invalid column name: " ~ column);
        enforce(!seen.canFind(column.toLower), "Duplicate column: " ~ column);
        ColumnType type;
        try
            type = columnTypeOf(types[i]);
        catch (Exception)
            throw new Exception("Invalid column type: " ~ types[i]);
        seen ~= column.toLower;
        defs ~= column ~ " " ~ typeName(type); // nie die Eingabe: VARCHAR); DROP gilt sonst auch als VARCHAR
    }
    enforce(defs.length, "A table needs at least one column");
    immutable target = storage.length ? parseStorage(storage) : TableStorage.memory;
    return "CREATE TABLE " ~ name ~ " (" ~ defs.join(", ") ~ ")"
        ~ (target == TableStorage.memory ? "" : " USING " ~ storageName(target));
}

/// WHERE-Bedingung aus dem JSON-Array der Originalwerte. Tabellen haben keinen Primärschlüssel,
/// daher trifft sie alle Zeilen mit genau diesen Werten.
string rowPredicate(ColumnStats[] cols, string matchJson) {
    auto values = parseJsonString(matchJson);
    enforce(values.isArray && values.length == cols.length, "Row does not match the table");
    string[] parts;
    foreach (i, c; cols) {
        auto v = values[i];
        parts ~= v.isNull ? c.name ~ " IS NULL"
            : c.name ~ " = " ~ toSqlLiteral(valueFromInput(c.type, v.get!string));
    }
    return parts.join(" AND ");
}

/// Trennt an Semikolons außerhalb von 'Textliteralen'.
string[] splitStatements(string text) {
    string[] result;
    size_t start;
    bool quoted;
    foreach (i, char c; text) {
        if (c == '\'')
            quoted = !quoted;
        else if (c == ';' && !quoted) {
            result ~= text[start .. i];
            start = i + 1;
        }
    }
    result ~= text[start .. $];
    string[] statements;
    foreach (s; result)
        if (s.strip.length)
            statements ~= s.strip;
    return statements;
}

string toCsv(string[] columns, Value[][] rows) {
    string quote(string s) {
        return `"` ~ s.replace(`"`, `""`) ~ `"`;
    }

    auto csv = columns.map!(quote).join(",") ~ "\r\n";
    foreach (row; rows)
        csv ~= row.map!(v => isNull(v) ? "" : quote(valueText(v))).join(",") ~ "\r\n";
    return csv;
}

unittest {
    import std.exception : assertThrown;

    assert(splitStatements("BEGIN; INSERT INTO t VALUES ('a;b', 'it''s;'); COMMIT;")
        == ["BEGIN", "INSERT INTO t VALUES ('a;b', 'it''s;')", "COMMIT"]);
    assert(splitStatements(" ; ").length == 0);

    assert(createTableSql("t", ["id", " ", "n"], ["INTEGER", "INTEGER", "VARCHAR"])
        == "CREATE TABLE t (id INTEGER, n VARCHAR)");
    assertThrown(createTableSql("t; x", ["a"], ["INTEGER"]));
    assertThrown(createTableSql("t", ["a) --"], ["INTEGER"]));
    assertThrown(createTableSql("t", ["a"], ["INTEGER); DROP"]));
    assertThrown(createTableSql("t", ["a", "A"], ["INTEGER", "INTEGER"]));
    assertThrown(createTableSql("t", [""], ["INTEGER"]));
    assert(createTableSql("t", ["a"], ["INTEGER"], "memory") == "CREATE TABLE t (a INTEGER)");
    assert(createTableSql("t", ["a"], ["INTEGER"], "File") == "CREATE TABLE t (a INTEGER) USING FILE");
    assert(createTableSql("t", ["a"], ["INTEGER"], "JSON") == "CREATE TABLE t (a INTEGER) USING JSON");
    assertThrown(createTableSql("t", ["a"], ["INTEGER"], "FILE; DROP"));

    ColumnStats id, text;
    id.name = "id";
    id.type = ColumnType.integer;
    text.name = "n";
    text.type = ColumnType.text;
    assert(rowPredicate([id, text], `["1","it's"]`) == "id = 1 AND n = 'it''s'");
    assert(rowPredicate([id, text], `[null,null]`) == "id IS NULL AND n IS NULL");
    assertThrown(rowPredicate([id, text], `["1"]`));
    assertThrown(rowPredicate([id, text], `["1 OR 1=1","x"]`));

    assert(toCsv(["a", "b"], [[Value(1L), nullValue], [Value(`x"y`), Value(1.5)]])
        == "\"a\",\"b\"\r\n\"1\",\r\n\"x\"\"y\",\"1.5\"\r\n");

    assert(selectSql("t", "a = 1", "b", true, 10, 20) == "SELECT * FROM t WHERE a = 1 ORDER BY b DESC LIMIT 10 OFFSET 20");
    assert(selectSql("t", "", "", false, 0, 0) == "SELECT * FROM t");
}
