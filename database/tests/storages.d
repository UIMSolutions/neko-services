/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Every storage keeps the same contract. PostgreSQL and MongoDB need a server: HDB_TEST_POSTGRES_URL and
/// HDB_TEST_MONGODB_URI (tests/databases.sh sets both); without them their part is skipped with a message.
module tests.storages;

version (unittest):

import neko.services.database.persistence.storages.blobs.factory;
import neko.services.database.domain;
import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
import neko.services.database.persistence.storages.blobs.mongo : MongoBlobStore;
import neko.services.database.ports.storages.blobs;
import core.time : Duration;
import neko.services.database.testing : runInEventLoop;
import std.algorithm : map;
import std.array : array;
import std.exception : assertThrown, enforce;
import std.file : exists, mkdirRecurse, rmdirRecurse, tempDir;
import std.path : buildPath;
import std.process : environment;
import std.stdio : stderr;
import std.uuid : randomUUID;

/// What the repositories rely on. `root` separates the entries of this run.
private void contract(IBlobStore store, string root) @safe {
    auto a = root ~ "/tenants/a/", b = root ~ "/tenants/b/";
    assert(!store.exists(a ~ "x") && store.list(root ~ "/tenants/a") == [] && !store.hasTree(root));
    assertThrown(store.read(a ~ "x"));
    store.remove(a ~ "x"); // nothing there: no error

    store.putText(a ~ "x", "one");
    store.putText(a ~ "x", "two");
    store.putText(b ~ "x", "of b");
    assert(store.getText(a ~ "x") == "two" && store.getText(b ~ "x") == "of b");
    assert(store.getText(a ~ "x", 2) == "tw");
    store.addText(a ~ "log", "1\n");
    store.addText(a ~ "log", "2\n");
    assert(store.getText(a ~ "log") == "1\n2\n");

    ubyte[] binary;
    foreach (i; 0 .. 300_000)
        binary ~= cast(ubyte)(i * 7);
    store.write(a ~ "deep/binary", binary);
    assert(store.read(a ~ "deep/binary") == binary);
    store.write(a ~ "empty", null);
    assert(store.exists(a ~ "empty") && store.read(a ~ "empty").length == 0);

    // Only the entries of this directory, by name, with their size
    auto entries = store.list(root ~ "/tenants/a");
    assert(entries.map!(e => e.name).array == ["empty", "log", "x"] && entries[1].size == 4);
    // Characters with a meaning in SQL patterns and regular expressions stay what they are
    store.putText(root ~ "/tenants/a_/x", "other");
    store.putText(root ~ "/tenants/a.b/x", "other");
    store.removeTree(root ~ "/tenants/a");
    assert(!store.hasTree(root ~ "/tenants/a") && !store.exists(a ~ "deep/binary"));
    assert(store.exists(root ~ "/tenants/a_/x") && store.exists(root ~ "/tenants/a.b/x") && store.exists(b ~ "x"));
    store.ping();
}

/// The contract, a second server, and a restart.
private void check(BlobStoreOptions options, string root) @trusted {
    auto store = openBlobStore(options);
    assert(store.kind == options.kind);
    store.claim();
    contract(store, root);
    auto second = openBlobStore(options);
    if (auto mongo = cast(MongoBlobStore) second)
        mongo.patience = Duration.zero;
    assertThrown(second.claim(), options.kind ~ ": a second server got the storage");
    second.close();
    store.putText(root ~ "/kept", "yes");
    store.close();

    store = openBlobStore(options);
    store.claim(); // free again after close
    assert(store.getText(root ~ "/kept") == "yes");
    store.removeTree(root);
    store.close();
}

private string scratch() {
    auto dir = buildPath(tempDir, "hdb-storages-" ~ randomUUID.toString);
    mkdirRecurse(dir);
    return dir;
}

unittest {
    contract(openBlobStore(BlobStoreOptions("memory")), "test");
}

unittest {
    auto dir = scratch;
    scope (exit)
        rmdirRecurse(dir);
    check(BlobStoreOptions("file", dir), dir ~ "/test");
}

unittest {
    auto dir = scratch;
    scope (exit)
        rmdirRecurse(dir);
    check(BlobStoreOptions("sqlite", dir, buildPath(dir, "hdb.db")), "test");
}

unittest {
    BlobStoreOptions o = {kind: "postgres", postgresUrl: environment.get("HDB_TEST_POSTGRES_URL", "")};
    if (o.postgresUrl.length == 0)
        return stderr.writeln("skipped: storage postgres (HDB_TEST_POSTGRES_URL is not set)");
    check(o, "test-" ~ randomUUID.toString);
}

unittest {
    BlobStoreOptions o = {kind: "mongodb", mongoUri: environment.get("HDB_TEST_MONGODB_URI", ""), mongoDatabase: "hdb_unittest"};
    if (o.mongoUri.length == 0)
        return stderr.writeln("skipped: storage mongodb (HDB_TEST_MONGODB_URI is not set)");
    if (auto failure = runInEventLoop({ check(o, "test-" ~ randomUUID.toString); }))
        throw failure;
}

unittest {
    assertThrown(openBlobStore(BlobStoreOptions("floppy")));
}

/// A storage that can fail, as when the database is down.
private final class FailingBlobStore : IBlobStore {
@safe:
    private MemoryBlobStore inner;
    bool down;
    size_t appends;

    this() { inner = new MemoryBlobStore; }
    private void check() { enforce(!down, "down"); }
    string kind() const { return "memory"; }
    bool exists(string key) { check(); return inner.exists(key); }
    immutable(ubyte)[] read(string key, size_t limit = 0) { check(); return inner.read(key, limit); }
    void write(string key, const(ubyte)[] content) { check(); inner.write(key, content); }
    void append(string key, const(ubyte)[] content) { ++appends; check(); inner.append(key, content); }
    void remove(string key) { check(); inner.remove(key); }
    BlobInfo[] list(string directory) { check(); return inner.list(directory); }
    bool hasTree(string directory) { check(); return inner.hasTree(directory); }
    void removeTree(string directory) { check(); inner.removeTree(directory); }
    void claim() {}
    void ping() { check(); }
    void close() {}
}

// A storage that is down: log entries wait, one attempt stands for many entries, and nothing is lost afterwards
unittest {
    import core.time : hours, Duration;
    import neko.services.database.persistence.storages.log_store : BlobLogStore;

    auto blobs = new FailingBlobStore;
    auto logs = new BlobLogStore("logs", blobs);
    LogEntry entry(LogKind kind, string message) {
        LogEntry e;
        e.kind = kind;
        e.message = message;
        return e;
    }

    logs.pause = 1.hours;
    logs.append(entry(LogKind.audit, "before"));
    blobs.down = true;
    foreach (i; 0 .. 100)
        logs.append(entry(LogKind.application, "failed"));
    assert(blobs.appends == 2 && logs.waitingEntries == 100);

    blobs.down = false;
    logs = new BlobLogStore("logs2", blobs);
    logs.pause = Duration.zero;
    blobs.down = true;
    logs.append(entry(LogKind.audit, "during"));
    blobs.down = false;
    logs.append(entry(LogKind.event, "after"));
    assert(logs.waitingEntries == 0);
    auto again = new BlobLogStore("logs2", blobs);
    assert(again.find(LogKind.audit, (ref const LogEntry e) => e.message == "during", 0, 10).total == 1);
    assert(again.find(LogKind.event, (ref const LogEntry e) => true, 0, 10).total == 1);
}
