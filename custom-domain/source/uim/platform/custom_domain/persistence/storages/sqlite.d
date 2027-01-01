/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Database storage: the documents in one SQLite table
///
///   documents(collection, tenant, key, doc)   primary key (collection, tenant, key)
///
/// WAL journal, so the server and the command line can share the database
/// file (writers wait up to 5 s for each other). A batch is one transaction
/// (BEGIN IMMEDIATE … COMMIT; ROLLBACK if the work throws).
module uim.platform.custom_domain.persistence.storages.sqlite;

import etc.c.sqlite3;
import std.string : fromStringz, toStringz;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class SqliteDocumentStore : IDocumentStore, ICustomDomainUnitOfWork {
  protected sqlite3* db;
  protected string path;
  protected size_t depth;

  /// path: database file ("data/custom-domain.db"; directories are created) or ":memory:".
  this(string path) @trusted {
    import std.file : exists, mkdirRecurse;
    import std.path : dirName;

    this.path = path;
    if (path != ":memory:") {
      auto dir = dirName(path);
      if (dir.length > 0 && !exists(dir))
        mkdirRecurse(dir);
    }
    auto rc = sqlite3_open_v2(path.toStringz, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, null);
    if (rc != SQLITE_OK) {
      auto message = db !is null ? sqlite3_errmsg(db).fromStringz.idup : "out of memory";
      if (db !is null)
        sqlite3_close(db);
      db = null;
      throw new Exception("Cannot open the SQLite database '" ~ path ~ "': " ~ message);
    }
    sqlite3_busy_timeout(db, 5000);
    exec("PRAGMA journal_mode=WAL");
    exec("PRAGMA synchronous=NORMAL");
    exec("CREATE TABLE IF NOT EXISTS documents (collection TEXT NOT NULL, tenant TEXT NOT NULL, key TEXT NOT NULL, "
        ~ "doc TEXT NOT NULL, PRIMARY KEY (collection, tenant, key)) WITHOUT ROWID");
  }

  string filePath() const {
    return path;
  }

  void close() @trusted {
    if (db !is null) {
      sqlite3_close(db);
      db = null;
    }
  }

  // ── IDocumentStore ────────────────────────────────────────────────────────

  Json[] all(string collection, string tenantId) {
    Json[] docs;
    query("SELECT doc FROM documents WHERE collection = ?1 AND tenant = ?2", [collection, tenantId], (string text) {
      docs ~= parse(text);
    });
    return docs;
  }

  Json get(string collection, string tenantId, string key) {
    Json doc = Json(null);
    query("SELECT doc FROM documents WHERE collection = ?1 AND tenant = ?2 AND key = ?3", [
      collection, tenantId, key
    ], (string text) { doc = parse(text); });
    return doc;
  }

  void put(string collection, string tenantId, string key, Json document) @trusted {
    run("INSERT INTO documents (collection, tenant, key, doc) VALUES (?1, ?2, ?3, ?4) "
        ~ "ON CONFLICT (collection, tenant, key) DO UPDATE SET doc = excluded.doc", [
        collection, tenantId, key, document.toString
      ]);
  }

  bool remove(string collection, string tenantId, string key) @trusted {
    run("DELETE FROM documents WHERE collection = ?1 AND tenant = ?2 AND key = ?3", [collection, tenantId, key]);
    return sqlite3_changes(db) > 0;
  }

  size_t count(string collection, string tenantId) {
    size_t n;
    query("SELECT COUNT(*) FROM documents WHERE collection = ?1 AND tenant = ?2", [collection, tenantId], (string text) {
      n = text.to!size_t;
    });
    return n;
  }

  // ── ICustomDomainUnitOfWork ────────────────────────────────────────────────────────

  void batch(scope void delegate() @safe work) {
    if (depth > 0) {
      depth++;
      scope (exit)
        depth--;
      work();
      return;
    }
    exec("BEGIN IMMEDIATE");
    depth++;
    try {
      work();
    } catch (Exception e) {
      depth--;
      exec("ROLLBACK");
      throw e;
    }
    depth--;
    exec("COMMIT");
  }

  // ── statements ────────────────────────────────────────────────────────────

  protected void exec(string sql) @trusted {
    char* error;
    if (sqlite3_exec(db, sql.toStringz, null, null, &error) != SQLITE_OK) {
      auto message = error !is null ? error.fromStringz.idup : "unknown error";
      sqlite3_free(error);
      throw new Exception("SQLite: " ~ message ~ " (" ~ sql ~ ")");
    }
  }

  /// Prepare, bind the texts, step through the rows (first column as text).
  protected void query(string sql, const string[] params, scope void delegate(string) @safe onRow) @trusted {
    sqlite3_stmt* stmt;
    if (sqlite3_prepare_v2(db, sql.toStringz, -1, &stmt, null) != SQLITE_OK)
      throw new Exception("SQLite: " ~ sqlite3_errmsg(db).fromStringz.idup);
    scope (exit)
      sqlite3_finalize(stmt);
    foreach (i, p; params)
      sqlite3_bind_text(stmt, cast(int) i + 1, p.ptr, cast(int) p.length, SQLITE_TRANSIENT);
    while (true) {
      auto rc = sqlite3_step(stmt);
      if (rc == SQLITE_DONE)
        break;
      if (rc != SQLITE_ROW)
        throw new Exception("SQLite: " ~ sqlite3_errmsg(db).fromStringz.idup);
      auto text = sqlite3_column_text(stmt, 0);
      auto length = sqlite3_column_bytes(stmt, 0);
      onRow(text is null ? "" : (cast(const(char)*) text)[0 .. length].idup);
    }
  }

  protected void run(string sql, const string[] params) {
    query(sql, params, (string _) {});
  }

  protected static Json parse(string text) @trusted {
    try
      return parseJsonString(text);
    catch (Exception)
      return Json(null);
  }
}

///
unittest {
  import std.file : tempDir, exists, rmdirRecurse;
  import std.path : buildPath, dirName;
  import std.uuid : randomUUID;

  auto file = buildPath(tempDir, "uim-cd-" ~ randomUUID.toString, "data.db");
  scope (exit)
    if (exists(dirName(file)))
      rmdirRecurse(dirName(file));
  auto store = new SqliteDocumentStore(file);
  store.put("c", "t", "a", Json(["v": Json(1), "text": Json("it's")]));
  store.put("c", "t", "a", Json(["v": Json(2), "text": Json("it's")]));
  store.put("c", "u", "a", Json(["v": Json(3)]));
  assert(store.count("c", "t") == 1 && store.get("c", "t", "a")["v"].get!long == 2);
  assert(store.get("c", "t", "x").type == Json.Type.null_ && store.all("c", "u").length == 1);
  store.batch(() {
    foreach (i; 0 .. 20)
      store.put("c", "t", i.to!string, Json(["i": Json(i)]));
  });
  assert(store.count("c", "t") == 21);
  bool failed;
  try
    store.batch(() {
      store.put("c", "t", "rolled-back", Json.emptyObject);
      throw new Exception("boom");
    });
  catch (Exception)
    failed = true;
  assert(failed && store.get("c", "t", "rolled-back").type == Json.Type.null_);
  assert(store.remove("c", "t", "a") && !store.remove("c", "t", "a"));
  auto other = new SqliteDocumentStore(file); // e.g. the CLI next to the server
  assert(other.count("c", "t") == 20);
  other.close();
  store.close();
}
