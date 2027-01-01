/// Every storage adapter must pass the same contract.
/// PostgreSQL and MongoDB run if AL_TEST_POSTGRES_URL or AL_TEST_MONGODB_URL is set.
module tests.storage_test;

import std.algorithm : map;
import std.array : array;
import std.exception : assertThrown;
import std.file : append, exists, write;
import std.path : buildPath;
import std.process : environment;
import std.stdio : writeln;
import tests.support;
import neko.services.auditlog;

private StoredDocument doc(string id, long time, string kind = "", string text = "x") {
  auto j = Json.emptyObject;
  j["id"] = id;
  j["text"] = text;
  j["number"] = 639_298_416_678_657_668L;
  j["list"] = Json([Json("a"), Json("b")]);
  return StoredDocument(id, time, kind, j);
}

private void checkContract(IDocumentStorage s) {
  // Unique names, so that the test can share a database
  auto a = "a-" ~ randomUUID().toString, b = "b-" ~ randomUUID().toString;
  s.ping();
  s.put(a, "logs", [doc("1", 100, "x"), doc("2", 200, "y"), doc("3", 300, "x", "日本 ' \" é")]);
  s.put(b, "logs", [doc("1", 100, "x", "other tenant")]);
  s.put(a, "other", [doc("1", 100)]);

  // Newest first, filters and paging
  assert(s.query(a, "logs").map!(d => d.id).array == ["3", "2", "1"], s.kind);
  assert(s.query(a, "logs", DocumentQuery(200, 0)).length == 2, s.kind);
  assert(s.query(a, "logs", DocumentQuery(0, 200)).length == 2, s.kind);
  assert(s.query(a, "logs", DocumentQuery(0, 0, ["x"])).map!(d => d.id).array == ["3", "1"], s.kind);
  assert(s.query(a, "logs", DocumentQuery(0, 0, ["x", "y"], 1, 1)).map!(d => d.id).array == ["2"], s.kind);
  assert(s.query(a, "logs", DocumentQuery(0, 0, null, 2, 0)).map!(d => d.id).array == ["1"], s.kind);
  assert(s.query(a, "logs", DocumentQuery(0, 0, null, 9, 5)).length == 0, s.kind);
  assert(s.count(a, "logs") == 3 && s.count(a, "logs", DocumentQuery(0, 0, ["y"])) == 1, s.kind);

  // Content survives unchanged
  StoredDocument d;
  assert(s.get(a, "logs", "3", d), s.kind);
  assert(d.timestamp == 300 && d.kind == "x" && d.content["text"].get!string == "日本 ' \" é", s.kind);
  assert(d.content["number"].get!long == 639_298_416_678_657_668L && d.content["list"].length == 2, s.kind);

  // Tenants do not see each other
  assert(s.get(b, "logs", "1", d) && d.content["text"].get!string == "other tenant", s.kind);
  assert(!s.get(b, "logs", "2", d), s.kind);
  assert(s.remove(b, "logs", ["2"]) == 0 && s.count(a, "logs") == 3, s.kind);

  // Overwrite, remove, purge, replace
  s.put(a, "logs", [doc("2", 250, "z")]);
  assert(s.count(a, "logs") == 3 && s.get(a, "logs", "2", d) && d.kind == "z", s.kind);
  assert(s.remove(a, "logs", ["1", "unknown"]) == 1, s.kind);
  assert(s.removeOlderThan(a, "logs", 300) == 1 && s.count(a, "logs") == 1, s.kind);
  s.replace(a, ["logs": [doc("9", 900)], "empty": null]);
  assert(s.query(a, "logs").map!(x => x.id).array == ["9"], s.kind);
  assert(s.count(a, "other") == 1, s.kind); // not named, not touched
  assert(s.count(b, "logs") == 1, s.kind);
  s.replace(a, ["logs": null, "other": null]);
  s.replace(b, ["logs": null]);
  assert(s.count(a, "logs") == 0 && s.query(a, "other").length == 0, s.kind);
}

unittest { // memory
  checkContract(new MemoryDocumentStorage());
}

unittest { // file, and again after a restart
  auto dir = TestDirectory.create();
  auto s = new FileDocumentStorage(dir.path);
  checkContract(s);
  s.put("t", "logs", [doc("1", 1), doc("2", 2)]);
  s.remove("t", "logs", ["1"]);
  s.close();

  auto again = new FileDocumentStorage(dir.path);
  assert(again.query("t", "logs").map!(d => d.id).array == ["2"]);
  assertThrown!AuditValidationException(again.put("../x", "logs", [doc("1", 1)]));
  again.close();

  // A crash in the middle of a write loses that entry only
  auto journal = buildPath(dir.path, "tenants", "t", "logs.jsonl");
  append(journal, `{"id":"3","ts":3,"do`);
  auto repaired = new FileDocumentStorage(dir.path);
  assert(repaired.count("t", "logs") == 1);
  repaired.put("t", "logs", [doc("4", 4)]);
  repaired.close();
  auto last = new FileDocumentStorage(dir.path);
  assert(last.count("t", "logs") == 2);
  last.close();
}

unittest { // file: data of earlier versions moves into per-tenant journals
  auto dir = TestDirectory.create();
  write(buildPath(dir.path, "audit_configs.json"), `{"schemaVersion":1,"collection":"audit_configs","records":[
    {"id":"c1","tenantId":"default","name":"Alt","createdAt":639298416615884851,"minimumSeverity":"warning","status":"enabled"}]}`);
  auto config = testConfig();
  config.storage = "file";
  config.dataDir = dir.path;
  auto c = testContainer(config);
  auto loaded = c.ports.manageAuditConfig.getAuditConfig(toId!TenantId("default"));
  assert(loaded.name == "Alt" && loaded.minimumSeverity == AuditSeverity.warning);
  assert(loaded.createdAt.stdTime == 639298416615884851);
  assert(!buildPath(dir.path, "audit_configs.json").exists);
  assert(buildPath(dir.path, "audit_configs.json.migrated").exists);
  c.storage.close();
}

unittest { // sqlite, and again after a restart
  auto dir = TestDirectory.create();
  auto path = buildPath(dir.path, "audit.db");
  auto s = new SqliteDocumentStorage(path);
  checkContract(s);
  s.put("t", "logs", [doc("1", 1)]);
  s.close();
  auto again = new SqliteDocumentStorage(path);
  assert(again.count("t", "logs") == 1);
  again.close();
}

unittest { // postgres
  auto url = environment.get("AL_TEST_POSTGRES_URL", "");
  if (url.length == 0)
    return writeln("SKIPPED: PostgreSQL storage (AL_TEST_POSTGRES_URL is not set)");
  auto s = new PostgresDocumentStorage(url);
  checkContract(s);
  s.close();
  writeln("PostgreSQL storage tested");
}

unittest { // mongodb
  auto url = environment.get("AL_TEST_MONGODB_URL", "");
  if (url.length == 0)
    return writeln("SKIPPED: MongoDB storage (AL_TEST_MONGODB_URL is not set)");
  auto s = new MongoDocumentStorage(url, "auditlog_test");
  checkContract(s);
  s.close();
  writeln("MongoDB storage tested");
}
