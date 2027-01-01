/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Opens the storage that the configuration names.
module neko.services.database.persistence.storages.blobs.factory;

import neko.services.database.persistence.storages.blobs;
import neko.services.database.ports.storages.blobs;
import std.string : join;

@safe:

static immutable string[] storageKinds = ["memory", "file", "sqlite", "postgres", "mongodb"];

struct BlobStoreOptions {
    string kind = "file";
    string directory = "data"; /// file: where the lock is; the repositories name their own paths
    string sqliteFile = "data/hdb.db";
    string postgresUrl;
    string mongoUri, mongoDatabase = "neko_database";
}

IBlobStore openBlobStore(BlobStoreOptions o) {
    switch (o.kind) {
    case "memory":
        return new MemoryBlobStore;
    case "file", "":
        return new FileBlobStore(o.directory);
    case "sqlite":
        return new SqliteBlobStore(o.sqliteFile);
    case "postgres":
        return new PostgresBlobStore(o.postgresUrl);
    case "mongodb":
        return new MongoBlobStore(o.mongoUri, o.mongoDatabase);
    default:
        throw new Exception("HDB_STORAGE: unknown storage '" ~ o.kind ~ "', expected one of " ~ storageKinds.join(", "));
    }
}
