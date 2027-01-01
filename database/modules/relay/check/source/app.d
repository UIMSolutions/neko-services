// SPDX-License-Identifier: Apache-2.0
module check_key_relay;
import neko.edge;
import neko.integration;
import neko.services.database.relay;
import neko.services.database.composition.model_routes;
import neko.services.database.persistence.repositories.offline_keys;
import neko.services.database.persistence.storages.blobs.scoped;
import neko.services.database.persistence.storages.blobs.sqlite;
import neko.services.database.persistence.storages.blobs.postgres;
import neko.services.database.ports.storages.blobs;
import std.exception : enforce;
import std.process : environment;

// Test-only authority and a transport that can lose the response.
final class TestLink : SyncAuthority, DispatchPolicy, DeliveryPort {
    KeyInbox inbox;
    bool drop;
    bool verifyReconnection(NodeScope node) @safe { return true; }
    bool permitsSync(NodeScope node) @safe { return true; }
    bool permits(TrustedContext actor, DispatchRequest request) @safe { return true; }
    bool deliver(DispatchRequest request) @safe {
        auto ok = inbox.deliver(request);
        enforce(ok, "Receiver rejected test event");
        return !drop;
    }
}

void check(IBlobStore delegate() open, string root) {
    auto node = NodeScope(NodeId.fromValue("station"), "a", "test");
    auto actor = TrustedContext("worker", "a", "test");
    foreach (step; 0 .. 3) {
        auto db = open();
        scope(exit) db.close();
        db.claim();
        auto source = new OfflineKeys(new ScopedBlobStore(db, root ~ "/source/a"));
        auto link = new TestLink;
        link.drop = step == 0;
        link.inbox = new KeyInbox(new ScopedBlobStore(db, root ~ "/receiver/a"), node, actor, link);
        auto relay = new KeyRelay(node, actor, source, link, link, link);
        relay.recordLink(LinkHealth.healthy);
        enforce(relay.reconnect());
        if (step == 0) {
            source.write("a", ModelKind.keys, ModelRow("material", "17"), ModelWrite.create);
            enforce(relay.poll() == SyncOutcome.indeterminate);
            enforce(db.exists(root ~ "/receiver/a/offline-keys/inbox.json"));
        } else if (step == 1) {
            enforce(source.pending("a").length == 1);
            enforce(relay.poll() == SyncOutcome.confirmed);
        } else {
            enforce(!source.pending("a").length);
            source.write("a", ModelKind.keys, ModelRow("material", "18"), ModelWrite.replace);
            enforce(relay.poll() == SyncOutcome.confirmed);
            db.removeTree(root);
        }
    }
}

void main() {
    import std.uuid : randomUUID;
    import std.file : mkdir, rmdirRecurse, tempDir;
    import std.path : buildPath;
    auto root = "test-" ~ randomUUID().toString();
    auto dir = buildPath(tempDir, root);
    mkdir(dir);
    scope(exit) rmdirRecurse(dir);
    check(() => new SqliteBlobStore(buildPath(dir, "test.db")), root);
    auto url = environment.get("HDB_TEST_POSTGRES_URL", "");
    if (url.length) check(() => new PostgresBlobStore(url), root);
}
