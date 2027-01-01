// SPDX-License-Identifier: Apache-2.0
module check_offline_keys;
import neko.services.database.composition.model_routes;
import neko.services.database.persistence.repositories.offline_keys;
import neko.services.database.persistence.storages.blobs.scoped;
import neko.services.database.persistence.storages.blobs.sqlite;
import neko.services.database.persistence.storages.blobs.postgres;
import neko.services.database.ports.storages.blobs;
import std.exception : enforce;
import std.process : environment;

void check(IBlobStore delegate() open, string root) {
    enum kind = ModelKind.keys;
    auto row = ModelRow("material-42", "stock=17");
    {
        auto db = open();
        scope(exit) db.close();
        db.claim();
        auto keys = new OfflineKeys(new ScopedBlobStore(db, root ~ "/a"));
        auto router = new ModelRouter(ModelBinding(kind, keys));
        router.write("a", kind, row, ModelWrite.create);
    }
    {
        auto db = open();
        scope(exit) db.close();
        db.claim();
        auto keys = new OfflineKeys(new ScopedBlobStore(db, root ~ "/a"));
        auto other = new OfflineKeys(new ScopedBlobStore(db, root ~ "/b"));
        enforce(other.pending("b").length == 0 && other.list("b", kind).length == 0);
        enforce(keys.list("a", kind) == [row]);
        enforce(keys.pending("a") == [KeyChange("a", 1, ModelWrite.create, row)]);
        keys.acknowledge("a", 1);
        enforce(keys.pending("a").length == 0 && keys.list("a", kind) == [row]);
        db.removeTree(root);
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
