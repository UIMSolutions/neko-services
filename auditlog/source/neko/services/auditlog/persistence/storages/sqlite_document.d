/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.storages.sqlite_document;

import d2sqlite3 : Database, Statement;
import std.file : mkdirRecurse;
import std.path : dirName;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// SQLite in one file, for the desktop and single servers.
class SqliteDocumentStorage : IDocumentStorage {
  private Database db;

  /// `path` is a file name or ":memory:".
  this(string path) @trusted {
    if (path != ":memory:")
      mkdirRecurse(path.dirName);
    db = Database(path);
    db.run("PRAGMA journal_mode = WAL");
    db.run("PRAGMA busy_timeout = 5000");
    db.run("PRAGMA synchronous = FULL"); // an audit log must survive a power cut
    foreach (sql; documentSchema)
      db.run(sql);
  }

  string kind() {
    return "sqlite";
  }

  StoredDocument[] query(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) @trusted {
    auto f = SqlFilter.of(tenant, collection, filter, (n) => "?");
    auto st = prepared("SELECT id, ts, kind, body FROM auditlog_documents" ~ f.where ~ sqlPage(filter, "-1"), f);
    StoredDocument[] found;
    foreach (row; st.execute())
      found ~= StoredDocument(row.peek!string(0), row.peek!long(1), row.peek!string(2),
        parseJsonString(row.peek!string(3)));
    return found;
  }

  size_t count(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) @trusted {
    auto f = SqlFilter.of(tenant, collection, filter, (n) => "?");
    return cast(size_t) prepared("SELECT COUNT(*) FROM auditlog_documents" ~ f.where, f).execute().oneValue!long;
  }

  bool get(string tenant, string collection, string id, out StoredDocument document) @trusted {
    auto st = db.prepare("SELECT ts, kind, body FROM auditlog_documents WHERE tenant = ? AND collection = ? AND id = ?");
    st.bindAll(tenant, collection, id);
    foreach (row; st.execute()) {
      document = StoredDocument(id, row.peek!long(0), row.peek!string(1), parseJsonString(row.peek!string(2)));
      return true;
    }
    return false;
  }

  void put(string tenant, string collection, StoredDocument[] documents) {
    transaction({ insert(tenant, collection, documents); });
  }

  size_t remove(string tenant, string collection, string[] ids) {
    size_t removed;
    transaction(() @trusted {
      auto st = db.prepare("DELETE FROM auditlog_documents WHERE tenant = ? AND collection = ? AND id = ?");
      foreach (id; ids) {
        st.inject(tenant, collection, id);
        removed += db.changes;
      }
    });
    return removed;
  }

  size_t removeOlderThan(string tenant, string collection, long before) @trusted {
    auto st = db.prepare("DELETE FROM auditlog_documents WHERE tenant = ? AND collection = ? AND ts < ?");
    st.inject(tenant, collection, before);
    return db.changes;
  }

  void replace(string tenant, StoredDocument[][string] collections) {
    transaction(() @trusted {
      foreach (name, documents; collections) {
        auto st = db.prepare("DELETE FROM auditlog_documents WHERE tenant = ? AND collection = ?");
        st.inject(tenant, name);
        insert(tenant, name, documents);
      }
    });
  }

  void ping() @trusted {
    db.execute("SELECT 1").oneValue!long;
  }

  void close() @trusted {
    db.close();
  }

  private Statement prepared(string sql, SqlFilter f) @trusted {
    auto st = db.prepare(sql);
    foreach (i, p; f.parameters)
      if (f.numeric.canFind(i))
        st.bind(cast(int) i + 1, p.to!long);
      else
        st.bind(cast(int) i + 1, p);
    return st;
  }

  private void insert(string tenant, string collection, StoredDocument[] documents) @trusted {
    auto st = db.prepare("INSERT OR REPLACE INTO auditlog_documents (tenant, collection, id, ts, kind, body)"
        ~ " VALUES (?, ?, ?, ?, ?, ?)");
    foreach (d; documents)
      st.inject(tenant, collection, d.id, d.timestamp, d.kind, d.content.toString);
  }

  private void transaction(scope void delegate() @safe work) @trusted {
    db.begin();
    scope (failure)
      db.rollback();
    work();
    db.commit();
  }
}
