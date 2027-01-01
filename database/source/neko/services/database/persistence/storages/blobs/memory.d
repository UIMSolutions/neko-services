/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blobs in the memory of the process: for development, tests and throwaway instances.
module neko.services.database.persistence.storages.blobs.memory;

import neko.services.database.ports.storages.blobs;
import std.algorithm : canFind, min, sort, startsWith;
import std.exception : enforce;

@safe:

final class MemoryBlobStore : IBlobStore {
    private immutable(ubyte)[][string] blobs;

    string kind() const {
        return "memory";
    }

    bool exists(string key) {
        synchronized (this)
            return (key in blobs) !is null;
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) {
        synchronized (this) {
            auto p = key in blobs;
            enforce(p !is null, "Not stored: " ~ key);
            return limit ? (*p)[0 .. min(limit, $)] : *p;
        }
    }

    void write(string key, const(ubyte)[] content) {
        synchronized (this)
            blobs[key] = content.idup;
    }

    void append(string key, const(ubyte)[] content) {
        synchronized (this)
            blobs[key] = blobs.get(key, null) ~ content.idup;
    }

    void remove(string key) {
        synchronized (this)
            blobs.remove(key);
    }

    BlobInfo[] list(string directory) {
        BlobInfo[] result;
        immutable prefix = directory ~ "/";
        synchronized (this)
            foreach (key, content; blobs)
                if (key.startsWith(prefix) && !key[prefix.length .. $].canFind('/'))
                    result ~= BlobInfo(key[prefix.length .. $], content.length);
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    bool hasTree(string directory) {
        synchronized (this)
            foreach (key; blobs.byKey)
                if (key.startsWith(directory ~ "/"))
                    return true;
        return false;
    }

    void removeTree(string directory) {
        synchronized (this)
            foreach (key; blobs.keys)
                if (key.startsWith(directory ~ "/"))
                    blobs.remove(key);
    }

    void claim() {
    }

    void ping() {
    }

    void close() {
    }
}
