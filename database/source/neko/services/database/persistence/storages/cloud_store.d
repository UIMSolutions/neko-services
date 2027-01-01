/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Ablage des Cloud-Zustands: eine JSON-Datei, atomar über eine temporäre Datei ersetzt.
module neko.services.database.persistence.storages.cloud_store;

import neko.services.database.persistence.storages.blobs : FileBlobStore;
import neko.services.database.ports.storages;
import std.file : exists, mkdirRecurse, readText, rename, write;
import std.path : dirName;
import vibe.data.json : Json, parseJsonString;

@safe:

final class BlobCloudStateStore : ICloudStateStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    Json load() {
        if (!blobs.exists(path))
            return Json.emptyObject;
        auto text = blobs.getText(path);
        return text.length ? parseJsonString(text, path) : Json.emptyObject;
    }

    void save(Json state) {
        blobs.putText(path, state.toPrettyString);
    }
}

final class MemoryCloudStateStore : ICloudStateStore {
    private Json state;

    this() {
        state = Json.emptyObject;
    }

    Json load() {
        return parseJsonString(state.toString);
    }

    void save(Json s) {
        state = parseJsonString(s.toString);
    }
}

unittest {
    import std.file : remove, tempDir;
    import std.path : buildPath;

    auto path = buildPath(tempDir, "hdb-cloud-test.json");
    scope (exit)
        if (exists(path))
            remove(path);
    auto store = new BlobCloudStateStore(path);
    assert(store.load().length == 0);
    store.save(Json(["a": Json(1)]));
    assert(new BlobCloudStateStore(path).load()["a"].get!int == 1);
}
