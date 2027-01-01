/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.storages.postgres_document;

import vibe.core.connectionpool : ConnectionPool, LockedConnection;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// PostgreSQL, for several service instances on one database.
class PostgresDocumentStorage : IDocumentStorage {
  private ConnectionPool!PqConnection pool;

  /// `url` is a libpq connection string or postgresql:// URL.
  this(string url, uint maxConnections = 8) @trusted {
    pool = new ConnectionPool!PqConnection(() @safe => new PqConnection(url), maxConnections);
    withConnection((PqConnection c) @safe {
      // Instances that start together must not race each other: CREATE IF NOT EXISTS is not safe for that
      c.run("BEGIN");
      scope (failure)
        rollback(c);
      c.run("SELECT pg_advisory_xact_lock(726174951)");
      foreach (sql; documentSchema)
        c.run(sql);
      c.run("COMMIT");
    });
  }

  string kind() {
    return "postgres";
  }

  StoredDocument[] query(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) {
    auto f = SqlFilter.of(tenant, collection, filter, (n) => "$" ~ n.to!string);
    StoredDocument[] found;
    withConnection((PqConnection c) @safe {
      foreach (row; c.run("SELECT id, ts, kind, body FROM auditlog_documents" ~ f.where ~ sqlPage(filter, "ALL"),
        f.parameters).rows)
        found ~= StoredDocument(row[0], row[1].to!long, row[2], parseJsonString(row[3]));
    });
    return found;
  }

  size_t count(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) {
    auto f = SqlFilter.of(tenant, collection, filter, (n) => "$" ~ n.to!string);
    size_t n;
    withConnection((PqConnection c) @safe {
      n = c.run("SELECT COUNT(*) FROM auditlog_documents" ~ f.where, f.parameters).rows[0][0].to!size_t;
    });
    return n;
  }

  bool get(string tenant, string collection, string id, out StoredDocument document) {
    StoredDocument found;
    bool exists;
    withConnection((PqConnection c) @safe {
      auto rows = c.run("SELECT ts, kind, body FROM auditlog_documents WHERE tenant = $1 AND collection = $2 AND id = $3",
        [tenant, collection, id]).rows;
      if (rows.length == 0)
        return;
      exists = true;
      found = StoredDocument(id, rows[0][0].to!long, rows[0][1], parseJsonString(rows[0][2]));
    });
    document = found;
    return exists;
  }

  void put(string tenant, string collection, StoredDocument[] documents) {
    transaction((PqConnection c) @safe { insert(c, tenant, collection, documents); });
  }

  size_t remove(string tenant, string collection, string[] ids) {
    size_t removed;
    transaction((PqConnection c) @safe {
      foreach (id; ids)
        removed += c.run("DELETE FROM auditlog_documents WHERE tenant = $1 AND collection = $2 AND id = $3",
          [tenant, collection, id]).affected;
    });
    return removed;
  }

  size_t removeOlderThan(string tenant, string collection, long before) {
    size_t removed;
    withConnection((PqConnection c) @safe {
      removed = c.run("DELETE FROM auditlog_documents WHERE tenant = $1 AND collection = $2 AND ts < $3",
        [tenant, collection, before.to!string]).affected;
    });
    return removed;
  }

  void replace(string tenant, StoredDocument[][string] collections) {
    transaction((PqConnection c) @safe {
      foreach (name, documents; collections) {
        c.run("DELETE FROM auditlog_documents WHERE tenant = $1 AND collection = $2", [tenant, name]);
        insert(c, tenant, name, documents);
      }
    });
  }

  void ping() {
    withConnection((PqConnection c) @safe { c.run("SELECT 1"); });
  }

  void close() @trusted {
    pool.removeUnused((PqConnection c) @safe nothrow {
      try
        c.close();
      catch (Exception) {
      }
    });
  }

  private static void insert(PqConnection c, string tenant, string collection, StoredDocument[] documents) {
    foreach (d; documents)
      c.run("INSERT INTO auditlog_documents (tenant, collection, id, ts, kind, body) VALUES ($1, $2, $3, $4, $5, $6)"
          ~ " ON CONFLICT (tenant, collection, id) DO UPDATE SET ts = EXCLUDED.ts, kind = EXCLUDED.kind, body = EXCLUDED.body",
        [tenant, collection, d.id, d.timestamp.to!string, d.kind, d.content.toString]);
  }

  private void transaction(scope void delegate(PqConnection) @safe work) {
    withConnection((PqConnection c) @safe {
      c.run("BEGIN");
      scope (failure)
        rollback(c);
      work(c);
      c.run("COMMIT");
    });
  }

  private static void rollback(PqConnection c) nothrow {
    try
      c.run("ROLLBACK");
    catch (Exception) {
      // The connection is gone, and the server rolls back by itself
    }
  }

  private void withConnection(scope void delegate(PqConnection) @safe work) @trusted {
    auto c = pool.lockConnection();
    // A connection that broke while idle: replace it. Nothing was sent on it yet.
    while (!c.isUsable) {
      pool.remove(c.__conn);
      c = pool.lockConnection();
    }
    scope (failure)
      if (!c.isUsable)
        c.close();
    work(c.__conn);
  }
}
