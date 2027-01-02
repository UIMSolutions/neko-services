/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blobs in one PostgreSQL table. libpq is loaded when this storage is used, so the other storages need no PostgreSQL
/// client on the machine. Calls block the thread, like those to a local disk.
module neko.services.database.persistence.storages.blobs.postgres;

import neko.services.database.ports.storages.blobs;
import core.sys.posix.dlfcn : dlopen, dlsym, RTLD_NOW;
import core.thread : Thread;
import core.time : msecs;
import std.conv : to;
import std.exception : enforce;
import std.string : fromStringz, strip, toStringz;

@safe:

private extern (C) nothrow @nogc @system {
    struct PGconn;
    struct PGresult;
    alias NoticeProcessor = void function(void*, const(char)*);
    __gshared {
        PGconn* function(const(char*)*, const(char*)*, int) PQconnectdbParams;
        int function(const PGconn*) PQstatus;
        void function(PGconn*) PQreset;
        void function(PGconn*) PQfinish;
        char* function(const PGconn*) PQerrorMessage;
        PGresult* function(PGconn*, const(char)*, int, const(uint)*, const(char*)*, const(int)*, const(int)*, int) PQexecParams;
        int function(const PGresult*) PQresultStatus;
        char* function(const PGresult*) PQresultErrorMessage;
        void function(PGresult*) PQclear;
        int function(const PGresult*) PQntuples;
        int function(const PGresult*) PQnfields;
        int function(const PGresult*, int, int) PQgetlength;
        char* function(const PGresult*, int, int) PQgetvalue;
        NoticeProcessor function(PGconn*, NoticeProcessor, void*) PQsetNoticeProcessor;
    }

    void ignoreNotice(void*, const(char)*) {
    }
}

private void loadLibrary() @trusted {
    if (PQconnectdbParams !is null)
        return;
    void* library;
    foreach (name; ["libpq.so.5", "libpq.so", "libpq.5.dylib"])
        if (library is null)
            library = dlopen(name.toStringz, RTLD_NOW);
    enforce(library !is null, "HDB_STORAGE=postgres needs the PostgreSQL client library (libpq5)");
    static foreach (name; ["PQstatus", "PQreset", "PQfinish", "PQerrorMessage", "PQexecParams", "PQresultStatus",
            "PQresultErrorMessage", "PQclear", "PQntuples", "PQnfields", "PQgetlength", "PQgetvalue", "PQsetNoticeProcessor", "PQconnectdbParams"]) {
        mixin(name ~ " = cast(typeof(" ~ name ~ ")) dlsym(library, \"" ~ name ~ "\");");
        mixin("enforce(" ~ name ~ " !is null, \"libpq has no " ~ name ~ "\");");
    }
}

final class PostgresBlobStore : IBlobStore {
    private enum lockKey = "7301815";
    private PGconn* connection;
    private bool owner, inTransaction;
    private bool reconnect;

    /// `url`: postgresql://user:password@host:5432/database?sslmode=require
    /// Disable reconnect for snapshot writers that must not continue after losing a session lock.
    this(string url, bool reconnect = true) @trusted {
        this.reconnect = reconnect;
        enforce(url.length, "HDB_STORAGE=postgres needs HDB_POSTGRES_URL");
        loadLibrary();
        const(char*)[4] names = ["connect_timeout".ptr, "application_name".ptr, "dbname".ptr, null];
        const(char*)[4] values = ["10".ptr, "neko-database".ptr, url.toStringz, null];
        connection = PQconnectdbParams(names.ptr, values.ptr, 1);
        if (connection is null || PQstatus(connection) != 0) {
            auto message = connection is null ? "out of memory" : PQerrorMessage(connection).fromStringz.strip.idup;
            close();
            throw new Exception("Cannot connect to PostgreSQL: " ~ message);
        }
        PQsetNoticeProcessor(connection, &ignoreNotice, null);
        run(`CREATE TABLE IF NOT EXISTS hdb_blobs (key TEXT COLLATE "C" NOT NULL, part BIGINT NOT NULL, data BYTEA NOT NULL, PRIMARY KEY (key, part))`);
    }

    string kind() const {
        return "postgres";
    }

    bool exists(string key) {
        synchronized (this)
            return run("SELECT 1 FROM hdb_blobs WHERE key = $1 LIMIT 1", [key]).length > 0;
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) {
        immutable(ubyte)[][][] rows;
        synchronized (this)
            rows = run("SELECT data FROM hdb_blobs WHERE key = $1 ORDER BY part" ~ (limit ? " LIMIT 1" : ""), [key]);
        enforce(rows.length, "Not stored: " ~ key);
        immutable(ubyte)[] content;
        foreach (row; rows)
            content ~= row[0];
        return limit && content.length > limit ? content[0 .. limit] : content;
    }

    void write(string key, const(ubyte)[] content) {
        synchronized (this) {
            run("BEGIN");
            inTransaction = true;
            scope (exit)
                inTransaction = false;
            scope (failure)
                try
                    run("ROLLBACK");
                catch (Exception) { // the connection is gone, and the transaction with it
                }
            run("DELETE FROM hdb_blobs WHERE key = $1", [key]);
            run("INSERT INTO hdb_blobs (key, part, data) VALUES ($1, 0, $2)", [key], content, true);
            run("COMMIT");
        }
    }

    void append(string key, const(ubyte)[] content) {
        synchronized (this)
            run("INSERT INTO hdb_blobs (key, part, data) SELECT $1::text, COALESCE(MAX(part) + 1, 0), $2::bytea FROM hdb_blobs WHERE key = $1",
                [key], content, true);
    }

    void remove(string key) {
        synchronized (this)
            run("DELETE FROM hdb_blobs WHERE key = $1", [key]);
    }

    BlobInfo[] list(string directory) {
        BlobInfo[] result;
        synchronized (this)
            foreach (row; run("SELECT substr(key, length($1) + 1), SUM(length(data))::text FROM hdb_blobs WHERE key > $1 AND key < $2 "
                    ~ "AND strpos(substr(key, length($1) + 1), '/') = 0 GROUP BY key ORDER BY key", [directory ~ "/", directory ~ "0"]))
                result ~= BlobInfo(cast(string) row[0], (cast(string) row[1]).to!ulong);
        return result;
    }

    bool hasTree(string directory) {
        synchronized (this)
            return run("SELECT 1 FROM hdb_blobs WHERE key > $1 AND key < $2 LIMIT 1", [directory ~ "/", directory ~ "0"]).length > 0;
    }

    void removeTree(string directory) {
        synchronized (this)
            run("DELETE FROM hdb_blobs WHERE key > $1 AND key < $2", [directory ~ "/", directory ~ "0"]);
    }

    /// A session lock: PostgreSQL releases it when this process ends. Waits up to 30 s for the predecessor of a
    /// rolling update.
    void claim() {
        synchronized (this) {
            foreach (attempt; 0 .. 60) {
                if (run("SELECT 1 WHERE pg_try_advisory_lock(" ~ lockKey ~ ")").length) {
                    owner = true;
                    return;
                }
                pause();
            }
        }
        throw new Exception("The storage is in use by another process (PostgreSQL advisory lock " ~ lockKey ~ ")");
    }

    void ping() {
        synchronized (this)
            run("SELECT 1");
    }

    void close() @trusted {
        if (connection !is null)
            PQfinish(connection);
        connection = null;
    }

    private static void pause() @trusted {
        Thread.sleep(500.msecs);
    }

    /// Runs a statement; the rows come back in binary format. The blob, if there is one, follows the texts.
    private immutable(ubyte)[][][] run(string sql, const string[] texts = null, const(ubyte)[] blob = null, bool withBlob = false) @trusted {
        enforce(connection !is null, "The PostgreSQL connection is closed");
        const(char)*[] values;
        int[] lengths, formats;
        foreach (t; texts) {
            values ~= t.toStringz;
            lengths ~= 0;
            formats ~= 0;
        }
        if (withBlob) {
            static immutable ubyte[1] empty = [0];
            values ~= cast(const(char)*)(blob.length ? blob.ptr : empty.ptr);
            lengths ~= cast(int) blob.length;
            formats ~= 1;
        }
        PGresult* execute() {
            return PQexecParams(connection, sql.toStringz, cast(int) values.length, null, values.ptr, lengths.ptr, formats.ptr, 1);
        }

        // A lost connection is opened again before the statement. A statement that failed on the way is not repeated:
        // it may have been executed, and an append would count twice.
        if (PQstatus(connection) != 0 && !inTransaction) {
            enforce(reconnect, "Storage session lost, restart the writer");
            PQreset(connection);
            if (owner && PQstatus(connection) == 0) {
                auto again = PQexecParams(connection, "SELECT 1 WHERE pg_try_advisory_lock(" ~ lockKey ~ ")", 0, null, null, null, null, 1);
                scope (exit)
                    PQclear(again);
                if (again is null || PQntuples(again) != 1) {
                    close();
                    throw new Exception("PostgreSQL: another process took over the storage");
                }
            }
        }
        auto result = execute();
        scope (exit)
            PQclear(result);
        immutable status = PQresultStatus(result);
        enforce(status == 1 || status == 2, "PostgreSQL: " ~ (result is null
                ? PQerrorMessage(connection).fromStringz.strip.idup : PQresultErrorMessage(result).fromStringz.strip.idup));
        immutable(ubyte)[][][] rows;
        foreach (r; 0 .. PQntuples(result)) {
            immutable(ubyte)[][] row;
            foreach (c; 0 .. PQnfields(result))
                row ~= (cast(ubyte*) PQgetvalue(result, r, c))[0 .. PQgetlength(result, r, c)].idup;
            rows ~= row;
        }
        return rows;
    }
}
