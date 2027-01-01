/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Blobs as files: the key is the path. Files are readable by their owner only, since they hold password hashes and
/// table contents. A write goes through a temporary file and rename.
module neko.services.database.persistence.storages.blobs.file;

import neko.services.database.ports.storages.blobs;
import std.algorithm : sort;
import std.conv : octal;
import std.exception : enforce;
static import std.file;
import std.path : baseName, buildPath, dirName;
import std.stdio : File;

@safe:

final class FileBlobStore : IBlobStore {
    private string claimed; // directory of the lock file
    private File lock;

    /// `directory`: where `claim` puts its lock file; the keys are complete paths.
    this(string directory = "") {
        claimed = directory;
    }

    string kind() const {
        return "file";
    }

    bool exists(string key) {
        return std.file.exists(key);
    }

    immutable(ubyte)[] read(string key, size_t limit = 0) @trusted {
        import std.exception : assumeUnique;

        return assumeUnique(cast(ubyte[])(limit ? std.file.read(key, limit) : std.file.read(key)));
    }

    void write(string key, const(ubyte)[] content) {
        ensureDirectory(key);
        auto tmp = key ~ ".tmp";
        auto f = File(tmp, "w");
        std.file.setAttributes(tmp, octal!600); // before there is anything to read
        f.rawWrite(content);
        f.flush();
        f.sync(); // otherwise rename could point to an empty file after a crash
        f.close();
        std.file.rename(tmp, key);
    }

    void append(string key, const(ubyte)[] content) {
        immutable created = !std.file.exists(key);
        if (created)
            ensureDirectory(key);
        auto f = File(key, "a");
        if (created)
            std.file.setAttributes(key, octal!600);
        f.rawWrite(content);
        f.flush();
        f.close();
    }

    void remove(string key) {
        if (std.file.exists(key))
            std.file.remove(key);
    }

    BlobInfo[] list(string directory) @trusted {
        if (!std.file.exists(directory))
            return null;
        BlobInfo[] result;
        foreach (e; std.file.dirEntries(directory, std.file.SpanMode.shallow))
            if (e.isFile)
                result ~= BlobInfo(baseName(e.name), e.size);
        result.sort!((a, b) => a.name < b.name);
        return result;
    }

    bool hasTree(string directory) {
        return std.file.exists(directory);
    }

    void removeTree(string directory) {
        if (std.file.exists(directory))
            std.file.rmdirRecurse(directory);
    }

    void claim() {
        if (claimed.length)
            lock = lockFile(buildPath(claimed, ".lock"));
    }

    void ping() {
        if (claimed.length == 0 || !std.file.exists(claimed))
            return;
        import std.conv : to;
        import std.process : thisProcessID;

        // a full or read-only disk shows up here
        auto probe = buildPath(claimed, ".probe-" ~ thisProcessID.to!string);
        std.file.write(probe, "ok");
        std.file.remove(probe);
    }

    void close() {
        lock = File.init;
    }

    private static void ensureDirectory(string key) {
        auto dir = dirName(key);
        if (dir.length && !std.file.exists(dir))
            std.file.mkdirRecurse(dir);
    }
}

/// An exclusive lock that ends with the process, however it ends.
package File lockFile(string path) @trusted {
    auto dir = dirName(path);
    if (dir.length && !std.file.exists(dir))
        std.file.mkdirRecurse(dir);
    auto f = File(path, "a");
    // flock and not File.tryLock (fcntl): it also holds against a second store in this process
    enum exclusive = 2, atOnce = 4; // LOCK_EX, LOCK_NB

    enforce(flock(f.fileno, exclusive | atOnce) == 0, "The storage is in use by another process (" ~ path ~ ")");
    return f;
}

private extern (C) int flock(int fd, int operation) @system nothrow @nogc; // druntime does not declare it
