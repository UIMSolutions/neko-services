/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Import and export against the SQL engine.
module tests.exchange;

version (unittest):

import neko.services.database;
import neko.services.database.application.dtos.exchange;
import neko.services.database.application.services.exchange : ExchangeService;
import std.exception : assertThrown, collectExceptionMsg;

private SqlService engine() {
    return new SqlService(new MemoryTableRepository);
}

private ExchangeService exchange(SqlService sql) {
    return new ExchangeService(sql, exchangeFormats());
}

/// A file goes out and comes back the same, in every format.
unittest {
    auto source = engine;
    source.execute("CREATE TABLE t (id INTEGER, name VARCHAR, price NUMERIC, day DATE, ok BOOLEAN)");
    source.execute(`INSERT INTO t VALUES (1, 'a "quoted", text; -- ''x''', 12345678901234567890.123, '2027-01-01', TRUE)`);
    source.execute("INSERT INTO t VALUES (2, NULL, NULL, NULL, FALSE)");
    source.execute("INSERT INTO t VALUES (-3, '', 0, '1999-12-31', NULL)");
    foreach (format; ["json", "yaml", "csv"]) {
        auto file = exchange(source).exportTables(format, ["t"]);
        assert(file.format == format && file.content.length);
        auto target = engine;
        target.execute("CREATE TABLE t (id INTEGER, name VARCHAR, price NUMERIC, day DATE, ok BOOLEAN)");
        auto report = exchange(target).importTables(ImportRequest(format, file.content, "t"));
        assert(report.tables == [ImportedTable("t", false, 3)], format);
        auto rows = target.execute("SELECT * FROM t ORDER BY id").rows, expected = source.execute("SELECT * FROM t ORDER BY id").rows;
        if (format == "csv") // an empty field is NULL
            expected[0][1] = rows[0][1];
        assert(rows == expected, format);
    }
}

/// JSON and YAML create the table with its types; CSV guesses them.
unittest {
    auto sql = engine;
    auto x = exchange(sql);
    x.importTables(ImportRequest("csv", "id,name,price\n1,Zoë,1.5\n2,x,2\n", "guessed"));
    auto types = sql.stats()[0].columns.map!(c => typeName(c.type)).array;
    assert(types[0 .. 2] == ["INTEGER", "VARCHAR"], types.to!string);
    assert(sql.execute("SELECT SUM(price) FROM guessed").rows[0][0].get!double == 3.5);
}

/// All or nothing, replace, and dry run.
unittest {
    auto sql = engine;
    auto x = exchange(sql);
    sql.execute("CREATE TABLE t (id INTEGER)");
    sql.execute("INSERT INTO t VALUES (1)");
    long count() {
        return sql.execute("SELECT COUNT(*) FROM t").rows[0][0].get!long;
    }

    auto message = collectExceptionMsg(x.importTables(ImportRequest("csv", "id\n2\nno number\n", "t")));
    assert(message.canFind("Not a") && count == 1, message);
    assert(x.importTables(ImportRequest("csv", "id\n2\n3\n", "t", ImportMode.replace, true)).dryRun && count == 1);
    x.importTables(ImportRequest("csv", "id\n2\n3\n", "t", ImportMode.replace));
    assert(count == 2);
    assertThrown(x.importTables(ImportRequest("csv", "id\n2\n", ""))); // no table name
    assertThrown(x.importTables(ImportRequest("csv", "nope\n2\n", "t")));
    assertThrown(x.importTables(ImportRequest("csv", "id\n2\n", "t; DROP TABLE t")));
    assertThrown(x.importTables(ImportRequest("xml", "<t/>", "t")));
    assertThrown(x.exportTables("json", ["missing"]));
    assert(count == 2);
    // No transaction is left open
    sql.execute("INSERT INTO t VALUES (9)");
}
