/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Export and import of tables. Everything goes through the SQL port the caller would use himself. So the tenant, the
/// rights, audit, workload limits and replication apply here without a second implementation.
module neko.services.database.application.services.exchange;

import neko.services.database.base;
import neko.services.database.application.dtos;
import neko.services.database.domain;
import neko.services.database.ports;
import std.exception : enforce;

@safe:

final class ExchangeService : IExchangeUseCase {
    private enum size_t rowsPerStatement = 500;
    private ISqlUseCase sql;
    private IExchangeFormat[] known;

    this(ISqlUseCase sql, IExchangeFormat[] formats) {
        this.sql = sql;
        known = formats;
    }

    string[] formats() {
        return known.map!(f => f.name).array;
    }

    ExportResult exportTables(string format, string[] tables) {
        auto f = formatOf(format);
        auto all = sql.stats();
        ExchangeTable[] result;
        foreach (name; tables.length ? tables : all.map!(t => t.table).array) {
            auto at = all.countUntil!(t => icmp(t.table, name) == 0);
            if (at < 0)
                throw new NotFound("Table not found: " ~ name);
            ExchangeTable t;
            t.name = all[at].table;
            t.storage = storageName(all[at].storage);
            t.columns = all[at].columns.map!(c => c.name).array;
            t.types = all[at].columns.map!(c => typeName(c.type)).array;
            foreach (row; sql.execute("SELECT * FROM " ~ t.name).rows)
                t.rows ~= row.map!(v => isNull(v) ? ExchangeCell("", true) : ExchangeCell(valueText(v))).array;
            result ~= t;
        }
        enforce(f.manyTables || result.length == 1, "The format " ~ f.name ~ " holds exactly one table: choose one");
        auto base = result.length == 1 ? result[0].name.toLower : "tables";
        return ExportResult(f.name, base ~ "." ~ f.name, f.contentType, f.encode(result));
    }

    ImportReport importTables(ImportRequest request) {
        auto f = formatOf(request.format);
        auto incoming = f.decode(request.content);
        auto only = request.table.strip;
        if (only.length)
            enforce(isSqlIdentifier(only), "Invalid table name: " ~ only);
        if (!f.manyTables) {
            enforce(only.length, "The format " ~ f.name ~ " needs the name of the target table");
            foreach (ref t; incoming)
                t.name = only;
        } else if (only.length) {
            incoming = incoming.filter!(t => icmp(t.name, only) == 0).array;
            if (incoming.length == 0)
                throw new NotFound("The file has no table " ~ only);
        }
        enforce(incoming.length, "The file has no tables");

        auto catalog = sql.stats(); // before BEGIN: an open transaction locks it. A table that changes until then fails the import
        ImportReport report;
        report.dryRun = request.dryRun;
        auto tx = sql.execute("BEGIN").transaction;
        bool open = true;
        scope (failure)
            if (open)
                try
                    sql.executeIn(tx, "ROLLBACK");
                catch (Exception) { // expired: then it is rolled back already
                }
        foreach (t; incoming)
            report.tables ~= importTable(tx, t, request.mode, catalog);
        open = false;
        sql.executeIn(tx, request.dryRun ? "ROLLBACK" : "COMMIT");
        return report;
    }

    private ImportedTable importTable(string tx, ExchangeTable t, ImportMode mode, TableStats[] catalog) {
        enforce(isSqlIdentifier(t.name), "Invalid table name: " ~ t.name);
        enforce(t.columns.length, "Table without columns: " ~ t.name);
        foreach (c; t.columns)
            enforce(isSqlIdentifier(c), "Invalid column name: " ~ c);
        enforce(t.types.length == 0 || t.types.length == t.columns.length, "Table " ~ t.name ~ ": types and columns do not match");

        ImportedTable result;
        result.name = t.name;
        ColumnDef[] target;
        foreach (known; catalog)
            if (icmp(known.table, t.name) == 0)
                target = known.columns.map!(c => ColumnDef(c.name, c.type)).array;
        if (target.length == 0) {
            auto types = t.types.length ? t.types.map!(columnTypeOf).array : guessTypes(t);
            foreach (i, c; t.columns)
                target ~= ColumnDef(c, types[i]);
            auto storage = t.storage.length ? parseStorage(t.storage) : TableStorage.memory;
            sql.executeIn(tx, "CREATE TABLE " ~ t.name ~ " (" ~ target.map!(d => d.name ~ " " ~ typeName(d.type)).join(", ") ~ ")"
                    ~ (storage == TableStorage.memory ? "" : " USING " ~ storageName(storage)));
            result.created = true;
        } else if (mode == ImportMode.replace)
            sql.executeIn(tx, "DELETE FROM " ~ t.name);

        // columns go by name: their order may differ, and missing ones become NULL
        auto source = new size_t[target.length];
        source[] = size_t.max;
        foreach (i, c; t.columns) {
            auto at = target.countUntil!(d => icmp(d.name, c) == 0);
            enforce(at >= 0, "Table " ~ t.name ~ " has no column " ~ c);
            enforce(source[at] == size_t.max, "Duplicate column: " ~ c);
            source[at] = i;
        }
        string[] tuples;
        void flush() {
            if (tuples.length)
                sql.executeIn(tx, "INSERT INTO " ~ t.name ~ " VALUES " ~ tuples.join(", "));
            tuples = null;
        }

        foreach (n, row; t.rows) {
            immutable where = "Table " ~ t.name ~ ", row " ~ (n + 1).to!string ~ ": ";
            enforce(row.length == t.columns.length, where ~ "The number of values does not match the columns");
            string[] literals;
            foreach (i, d; target) {
                if (source[i] == size_t.max || row[source[i]].isNull) {
                    literals ~= "NULL";
                    continue;
                }
                try
                    literals ~= toSqlLiteral(valueFromInput(d.type, row[source[i]].text));
                catch (Exception e)
                    throw new Exception(where ~ d.name ~ ": " ~ e.msg);
            }
            tuples ~= "(" ~ literals.join(", ") ~ ")";
            if (tuples.length == rowsPerStatement)
                flush();
        }
        flush();
        result.rows = t.rows.length;
        return result;
    }

    private IExchangeFormat formatOf(string name) {
        foreach (f; known)
            if (f.name == name.strip.toLower)
                return f;
        throw new Exception("Unknown format '" ~ name ~ "', expected one of " ~ formats.join(", "));
    }
}

/// The narrowest type that takes every value of a column: whole numbers, numbers, booleans, otherwise text.
private ColumnType[] guessTypes(ExchangeTable t) {
    ColumnType[] result;
    foreach (i, _; t.columns) {
        ColumnType found = ColumnType.text;
        foreach (type; [ColumnType.integer, ColumnType.decimal, ColumnType.boolean]) {
            bool fits = true, any;
            foreach (row; t.rows) {
                if (i >= row.length || row[i].isNull)
                    continue;
                any = true;
                // 007 and +49 are labels, not numbers
                auto text = row[i].text;
                try
                    fits = valueText(valueFromInput(type, text)) == text || type == ColumnType.decimal && isPlainNumber(text);
                catch (Exception)
                    fits = false;
                if (!fits)
                    break;
            }
            if (fits && any) {
                found = type;
                break;
            }
        }
        result ~= found;
    }
    return result;
}

private bool isPlainNumber(string text) {
    import std.regex : ctRegex, matchFirst;

    return !matchFirst(text, ctRegex!`^-?(0|[1-9]\d{0,14})(\.\d{1,15})?$`).empty;
}
