/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Where a tenant that is a replica gets its data from. Holds a password, so the storage keeps it private.
module neko.services.database.persistence.storages.replication_store;

import neko.services.database.persistence.storages.blobs : FileBlobStore;
import neko.services.database.ports;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Ausgehender Adapter: Einstellungen der Replikation eines Mandanten als JSON-Datei. Sie enthält das Passwort
/// für die Quelle und ist deshalb nur für den Besitzer lesbar.
final class BlobReplicationConfigStore : IReplicationConfigStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    ReplicationConfig load() {
        ReplicationConfig c;
        if (!blobs.exists(path))
            return c;
        auto j = parseJsonString(blobs.getText(path));
        c.enabled = j["enabled"].get!bool;
        c.url = j["url"].get!string;
        c.tenant = j["tenant"].get!string;
        c.user = j["user"].get!string;
        c.password = j["password"].get!string;
        c.intervalSeconds = j["intervalSeconds"].get!int;
        return c;
    }

    void save(ReplicationConfig c) {
        auto j = Json.emptyObject;
        j["enabled"] = c.enabled;
        j["url"] = c.url;
        j["tenant"] = c.tenant;
        j["user"] = c.user;
        j["password"] = c.password;
        j["intervalSeconds"] = c.intervalSeconds;
        blobs.putText(path, j.toPrettyString());
    }
}
