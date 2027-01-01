/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The view one tenant has of the storage: every key is relative to the directory of the tenant, and no key leads out of
/// it. The repositories of a tenant get nothing but this object.
module neko.services.database.persistence.storages.blobs.scoped;

import neko.services.database.ports.storages.blobs;
import std.algorithm : canFind, startsWith;
import std.exception : enforce;
import std.string : split;

@safe:

final class ScopedBlobStore : IBlobStore {
    private IBlobStore inner;
    private string root;

    this(IBlobStore inner, string root) {
        enforce(root.length, "A tenant needs a directory");
        this.inner = inner;
        this.root = root;
    }

    /// Logical tenant name only. Moving the storage root does not change it.
    string scopeName() const {
        import std.path : baseName;
        return baseName(root);
    }

    string kind() const {
        return inner.kind;
    }

    bool exists(string key) {
        return inner.exists(at(key));
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) {
        return inner.read(at(key), limit);
    }

    void write(string key, const(ubyte)[] content) {
        inner.write(at(key), content);
    }

    void append(string key, const(ubyte)[] content) {
        inner.append(at(key), content);
    }

    void remove(string key) {
        inner.remove(at(key));
    }

    BlobInfo[] list(string directory) {
        return inner.list(at(directory));
    }

    bool hasTree(string directory) {
        return inner.hasTree(at(directory));
    }

    void removeTree(string directory) {
        inner.removeTree(at(directory));
    }

    void claim() {
        inner.claim();
    }

    void ping() {
        inner.ping();
    }

    /// The storage is shared; whoever opened it closes it.
    void close() {
    }

    private string at(string key) {
        enforce(key.length && !key.startsWith("/") && !key.split("/").canFind("..") && !key.split("/").canFind("."),
            "Key outside of the tenant: " ~ key);
        return root ~ "/" ~ key;
    }
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import std.exception : assertThrown;

    auto shared_ = new MemoryBlobStore;
    auto a = new ScopedBlobStore(shared_, "tenants/a"), b = new ScopedBlobStore(shared_, "tenants/b");
    a.putText("x/1", "secret");
    assert(!b.exists("x/1") && b.list("x").length == 0 && shared_.exists("tenants/a/x/1"));
    foreach (key; ["../a/x/1", "x/../../a/x/1", "/etc/passwd", "", "./x"])
        assertThrown(b.exists(key));
}
