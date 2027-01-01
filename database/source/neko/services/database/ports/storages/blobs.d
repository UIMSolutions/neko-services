/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port below every repository: named byte sequences. Tables, statement logs, backups, users, roles, tenants,
/// protocols and the cloud state are all kept through it, so one implementation per technology (memory, file,
/// SQLite, PostgreSQL, MongoDB) is enough to move the whole service.
module neko.services.database.ports.storages.blobs;

@safe:

/// Name (last part of the key) and size of an entry.
struct BlobInfo {
    string name;
    ulong size;
}

/// Keys look like paths: "data/tenants/acme/hdb.log". Implementations may be called from several threads.
interface IBlobStore {
    /// "memory", "file", "sqlite", "postgres" or "mongodb".
    string kind() const;
    bool exists(string key);
    /// The content; `limit` > 0 returns at most that many bytes from the start. Throws if the key does not exist.
    immutable(ubyte)[] read(string key, size_t limit = 0);
    /// Replaces the content as a whole: readers and a restart see the old or the new one, never a part.
    void write(string key, const(ubyte)[] content);
    /// Adds to the end, creating the entry if needed. One call is atomic.
    void append(string key, const(ubyte)[] content);
    /// Does nothing if the key does not exist.
    void remove(string key);
    /// Entries directly in `directory`, ordered by name.
    BlobInfo[] list(string directory);
    /// Whether anything is stored below `directory`.
    bool hasTree(string directory);
    void removeTree(string directory);
    /// Makes this process the only writer. Throws if another one is. Tables live in the memory of the process, so two
    /// servers on one storage would overwrite each other.
    void claim();
    /// Throws if the storage does not answer (readiness check).
    void ping();
    void close();
}

/// Text access for the repositories.
string getText(IBlobStore blobs, string key, size_t limit = 0) {
    import std.utf : validate;

    auto text = cast(string) blobs.read(key, limit);
    if (limit == 0) // a limit may cut a character
        validate(text);
    return text;
}

/// ditto
void putText(IBlobStore blobs, string key, string text) {
    blobs.write(key, cast(immutable(ubyte)[]) text);
}

/// ditto
void addText(IBlobStore blobs, string key, string text) {
    blobs.append(key, cast(immutable(ubyte)[]) text);
}
