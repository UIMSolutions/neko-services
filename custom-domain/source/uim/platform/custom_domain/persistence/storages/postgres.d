/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// PostgreSQL storage (libpq): the documents in one table, like SQLite
///
///   documents(collection, tenant, key, doc)   primary key (collection, tenant, key)
///
/// Several instances of the service may share the database. A batch is one
/// transaction (ROLLBACK if the work throws). A lost connection is opened
/// again; inside of a batch the error is reported, since its first part is gone.
///
/// Calls block the thread, like those of SQLite: a statement reads or writes
/// one document or the documents of one tenant.
module uim.platform.custom_domain.persistence.storages.postgres;

version (CustomDomainPostgres):

import std.string : fromStringz, toStringz;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// The part of libpq that is needed (libpq-fe.h; stable since PostgreSQL 9).
private extern (C) nothrow @nogc @system {
  struct PGconn;
  struct PGresult;
  PGconn* PQconnectdbParams(const(char*)* keywords, const(char*)* values, int expandDbname);
  int PQstatus(const PGconn*);
  void PQreset(PGconn*);
  void PQfinish(PGconn*);
  char* PQerrorMessage(const PGconn*);
  PGresult* PQexecParams(PGconn*, const(char)* command, int count, const(uint)* types, const(char*)* values,
    const(int)* lengths, const(int)* formats, int resultFormat);
  int PQresultStatus(const PGresult*);
  char* PQresultErrorMessage(const PGresult*);
  void PQclear(PGresult*);
  int PQntuples(const PGresult*);
  int PQgetlength(const PGresult*, int row, int column);
  char* PQgetvalue(const PGresult*, int row, int column);
  char* PQcmdTuples(PGresult*);
  char* PQcmdStatus(PGresult*);
  alias NoticeProcessor = void function(void* arg, const(char)* message) nothrow @nogc @system;
  NoticeProcessor PQsetNoticeProcessor(PGconn*, NoticeProcessor, void* arg);
}

private extern (C) void ignoreNotice(void*, const(char)*) nothrow @nogc @system {
}

private enum int connectionOk = 0;
private enum int commandOk = 1;
private enum int tuplesOk = 2;

class PostgresDocumentStore : IDocumentStore, ICustomDomainUnitOfWork {
  protected PGconn* connection;
  protected size_t depth;
  protected string lastCommand; /// "COMMIT", or "ROLLBACK" for the COMMIT of a failed transaction

  /// url: "postgresql://user:password@host:5432/database?sslmode=require".
  this(string url) @trusted {
    enforce(url.length > 0, "storage 'postgres' needs a postgresUrl");
    // parameters before dbname are defaults, the URL may set them too
    const(char*)[4] names = ["connect_timeout".ptr, "application_name".ptr, "dbname".ptr, null];
    const(char*)[4] values = ["10".ptr, "custom-domain".ptr, url.toStringz, null];
    connection = PQconnectdbParams(names.ptr, values.ptr, 1);
    if (connection is null || PQstatus(connection) != connectionOk) {
      auto message = connection is null ? "out of memory" : lastError;
      close();
      throw new Exception("Cannot connect to PostgreSQL: " ~ message);
    }
    PQsetNoticeProcessor(connection, &ignoreNotice, null);
    batch(() {
      run("SELECT pg_advisory_xact_lock(7301814)"); // instances that start at the same time
      run("CREATE TABLE IF NOT EXISTS documents (collection TEXT NOT NULL, tenant TEXT NOT NULL, key TEXT NOT NULL, "
        ~ "doc TEXT NOT NULL, PRIMARY KEY (collection, tenant, key))");
    });
  }

  void close() @trusted {
    if (connection !is null)
      PQfinish(connection);
    connection = null;
  }

  protected string lastError() @trusted {
    return PQerrorMessage(connection).fromStringz.strip.idup;
  }

  // ── IDocumentStore ────────────────────────────────────────────────────────

  Json[] all(string collection, string tenantId) {
    Json[] docs;
    run("SELECT doc FROM documents WHERE collection = $1 AND tenant = $2", [collection, tenantId], (string text) {
      docs ~= parseJsonString(text);
    });
    return docs;
  }

  Json get(string collection, string tenantId, string key) {
    Json doc = Json(null);
    run("SELECT doc FROM documents WHERE collection = $1 AND tenant = $2 AND key = $3", [collection, tenantId, key],
      (string text) { doc = parseJsonString(text); });
    return doc;
  }

  void put(string collection, string tenantId, string key, Json document) {
    run("INSERT INTO documents (collection, tenant, key, doc) VALUES ($1, $2, $3, $4) "
        ~ "ON CONFLICT (collection, tenant, key) DO UPDATE SET doc = excluded.doc",
      [collection, tenantId, key, document.toString]);
  }

  bool remove(string collection, string tenantId, string key) {
    return run("DELETE FROM documents WHERE collection = $1 AND tenant = $2 AND key = $3", [collection, tenantId, key]) > 0;
  }

  size_t count(string collection, string tenantId) {
    size_t n;
    run("SELECT COUNT(*) FROM documents WHERE collection = $1 AND tenant = $2", [collection, tenantId], (string text) {
      n = text.to!size_t;
    });
    return n;
  }

  // ── ICustomDomainUnitOfWork ───────────────────────────────────────────────

  void batch(scope void delegate() @safe work) {
    if (depth > 0)
      return work();
    run("BEGIN");
    depth++;
    try {
      work();
    } catch (Exception e) {
      depth--;
      try
        run("ROLLBACK");
      catch (Exception) { // the connection is gone and the transaction with it
      }
      throw e;
    }
    scope (exit)
      depth--; // afterwards: a connection lost by now must not be replaced before the COMMIT
    enforce(run("COMMIT") == 0 && lastCommand == "COMMIT", "PostgreSQL: the changes were rolled back");
  }

  // ── statements ────────────────────────────────────────────────────────────

  /// Run a statement; onRow gets the first column. Returns the changed rows.
  protected size_t run(string sql, const string[] params = null, scope void delegate(string) @safe onRow = null) @trusted {
    if (PQstatus(connection) != connectionOk && depth == 0)
      PQreset(connection);
    auto result = execute(sql, params);
    // every statement may run twice: inserts replace, and BEGIN starts afresh
    if (PQstatus(connection) != connectionOk && depth == 0) {
      PQclear(result);
      PQreset(connection);
      result = execute(sql, params);
    }
    scope (exit)
      PQclear(result);
    auto status = PQresultStatus(result);
    if (status != commandOk && status != tuplesOk)
      throw new Exception("PostgreSQL: " ~ (result is null ? lastError : PQresultErrorMessage(result).fromStringz.strip.idup));
    if (onRow !is null)
      foreach (row; 0 .. PQntuples(result))
        onRow(PQgetvalue(result, row, 0)[0 .. PQgetlength(result, row, 0)].idup);
    lastCommand = PQcmdStatus(result).fromStringz.idup;
    auto changed = PQcmdTuples(result).fromStringz;
    return changed.length ? changed.to!size_t : 0;
  }

  private PGresult* execute(string sql, const string[] params) @system {
    const(char)*[] values;
    foreach (p; params)
      values ~= p.toStringz;
    return PQexecParams(connection, sql.toStringz, cast(int) values.length, null, values.ptr, null, null, 0);
  }
}
