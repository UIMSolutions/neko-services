/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blobs in one SQLite database. An entry consists of parts: `append` adds one, `write` replaces them all.
module neko.services.database.persistence.storages.blobs.sqlite;

import etc.c.sqlite3;
import neko.services.database.persistence.storages.blobs.file : lockFile;
import neko.services.database.ports.storages.blobs;
import std.conv : to;
import std.exception : enforce;
import std.stdio : File;
import std.string : fromStringz, toStringz;

@safe:

final class SqliteBlobStore : IBlobStore {
    private sqlite3* db;
    private string path;
    private File lock;

    /// `path`: database file (directories are created) or ":memory:".
    this(string path) @trusted {
        import std.file : exists, mkdirRecurse, setAttributes;
        import std.conv : octal;
        import std.path : dirName;

        this.path = path;
        if (path != ":memory:" && !exists(dirName(path)))
            mkdirRecurse(dirName(path));
        if (sqlite3_open_v2(path.toStringz, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, null) != SQLITE_OK) {
            auto message = db is null ? "out of memory" : sqlite3_errmsg(db).fromStringz.idup;
            close();
            throw new Exception("Cannot open the SQLite database " ~ path ~ ": " ~ message);
        }
        if (path != ":memory:")
            setAttributes(path, octal!600);
        sqlite3_busy_timeout(db, 5000);
        run("PRAGMA journal_mode=WAL");
        run("PRAGMA synchronous=FULL");
        run("CREATE TABLE IF NOT EXISTS hdb_blobs (key TEXT NOT NULL, part INTEGER NOT NULL, data BLOB NOT NULL, PRIMARY KEY (key, part))");
    }

    string kind() const {
        return "sqlite";
    }

    bool exists(string key) {
        bool found;
        synchronized (this)
            run("SELECT 1 FROM hdb_blobs WHERE key = ?1 LIMIT 1", [key], null, (scope row) { found = true; });
        return found;
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) {
        immutable(ubyte)[] content;
        bool found;
        synchronized (this)
            run("SELECT data FROM hdb_blobs WHERE key = ?1 ORDER BY part" ~ (limit ? " LIMIT 1" : ""), [key], null, (scope row) {
                found = true;
                content ~= row.bytes(0);
            });
        enforce(found, "Not stored: " ~ key);
        return limit && content.length > limit ? content[0 .. limit] : content;
    }

    void write(string key, const(ubyte)[] content) {
        transaction({
            run("DELETE FROM hdb_blobs WHERE key = ?1", [key]);
            run("INSERT INTO hdb_blobs (key, part, data) VALUES (?1, 0, ?2)", [key], content);
        });
    }

    void append(string key, const(ubyte)[] content) {
        synchronized (this)
            run("INSERT INTO hdb_blobs (key, part, data) SELECT ?1, COALESCE(MAX(part) + 1, 0), ?2 FROM hdb_blobs WHERE key = ?1", [key], content);
    }

    void remove(string key) {
        synchronized (this)
            run("DELETE FROM hdb_blobs WHERE key = ?1", [key]);
    }

    BlobInfo[] list(string directory) {
        BlobInfo[] result;
        synchronized (this)
            run("SELECT substr(key, length(?1) + 1), SUM(length(data)) FROM hdb_blobs WHERE key > ?1 AND key < ?2 "
                    ~ "AND instr(substr(key, length(?1) + 1), '/') = 0 GROUP BY key ORDER BY key",
                [directory ~ "/", directory ~ "0"], null, (scope row) {
                    result ~= BlobInfo(row.text(0), row.text(1).to!ulong);
                });
        return result;
    }

    bool hasTree(string directory) {
        bool found;
        synchronized (this)
            run("SELECT 1 FROM hdb_blobs WHERE key > ?1 AND key < ?2 LIMIT 1", [directory ~ "/", directory ~ "0"], null,
                (scope row) { found = true; }); // '0' follows '/'
        return found;
    }

    void removeTree(string directory) {
        synchronized (this)
            run("DELETE FROM hdb_blobs WHERE key > ?1 AND key < ?2", [directory ~ "/", directory ~ "0"]);
    }

    void claim() {
        if (path != ":memory:")
            lock = lockFile(path ~ ".lock");
    }

    void ping() {
        synchronized (this)
            run("SELECT 1");
    }

    void close() @trusted {
        if (db !is null)
            sqlite3_close(db);
        db = null;
        lock = File.init;
    }

    private void transaction(scope void delegate() @safe work) {
        synchronized (this) {
            run("BEGIN IMMEDIATE");
            scope (failure)
                run("ROLLBACK");
            work();
            run("COMMIT");
        }
    }

    private static struct Row {
        private sqlite3_stmt* statement;

        immutable(ubyte)[] bytes(int column) scope @trusted {
            auto p = cast(const(ubyte)*) sqlite3_column_blob(statement, column);
            return p is null ? null : p[0 .. sqlite3_column_bytes(statement, column)].idup;
        }

        string text(int column) scope @trusted {
            return sqlite3_column_text(statement, column).fromStringz.idup;
        }
    }

    /// Binds the texts as ?1, ?2, … and the blob, if there is one, after them.
    private void run(string sql, const string[] texts = null, const(ubyte)[] blob = null,
        scope void delegate(scope Row) @safe onRow = null) @trusted {
        enforce(db !is null, "The SQLite database is closed");
        sqlite3_stmt* statement;
        enforce(sqlite3_prepare_v2(db, sql.toStringz, -1, &statement, null) == SQLITE_OK, error());
        scope (exit)
            sqlite3_finalize(statement);
        foreach (i, t; texts)
            sqlite3_bind_text(statement, cast(int) i + 1, t.ptr, cast(int) t.length, SQLITE_TRANSIENT);
        if (sqlite3_bind_parameter_count(statement) > texts.length) {
            immutable at = cast(int) texts.length + 1;
            if (blob.length)
                sqlite3_bind_blob(statement, at, blob.ptr, cast(int) blob.length, SQLITE_TRANSIENT);
            else
                sqlite3_bind_zeroblob(statement, at, 0);
        }
        while (true) {
            immutable rc = sqlite3_step(statement);
            if (rc == SQLITE_DONE)
                return;
            enforce(rc == SQLITE_ROW, error());
            if (onRow !is null)
                onRow(Row(statement));
        }
    }

    private string error() @trusted {
        return "SQLite: " ~ sqlite3_errmsg(db).fromStringz.idup;
    }
}
