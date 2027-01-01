module neko.services.database.persistence.storages.tenant_store;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;
version (unittest) import neko.services.database;
import std.file : exists, mkdirRecurse, readText, rename;
import std.path : dirName;
import std.stdio : File;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Ausgehender Adapter: Liste der Mandanten als JSON-Datei. Eine beschädigte Datei bricht den Start ab,
/// statt Mandanten stillschweigend zu verlieren.
final class BlobTenantStore : ITenantStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    Tenant[] load() {
        Tenant[] tenants;
        if (!blobs.exists(path))
            return tenants;
        foreach (j; parseJsonString(blobs.getText(path))["tenants"].byValue) {
            string[] networks; // fehlt bei Mandanten aus der Zeit vor den Netzlisten
            if (j["networks"].type != Json.Type.undefined)
                foreach (n; j["networks"].byValue)
                    networks ~= n.get!string;
            parseNetworks(networks); // eine ungültige Liste bricht den Start ab
            tenants ~= Tenant(validTenantName(j["name"].get!string), j["label"].get!string, j["active"].get!bool, networks);
        }
        return tenants;
    }

    void save(Tenant[] tenants) {
        auto list = Json.emptyArray;
        foreach (t; tenants) {
            auto j = Json.emptyObject;
            j["name"] = t.name;
            j["label"] = t.label;
            j["active"] = t.active;
            auto networks = Json.emptyArray;
            foreach (n; t.networks)
                networks ~= Json(n);
            j["networks"] = networks;
            list ~= j;
        }
        auto document = Json.emptyObject;
        document["tenants"] = list;

        blobs.putText(path, document.toPrettyString());
    }
}

unittest {
    import std.exception : assertThrown;
    import std.file : remove, tempDir, write;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    auto path = buildPath(tempDir, "hdb-tenants-" ~ randomUUID().toString ~ ".json");
    scope (exit)
        if (exists(path))
            remove(path);

    auto store = new BlobTenantStore(path);
    assert(store.load().length == 0);
    store.save([Tenant("acme", "Acme Corp", false, ["10.0.0.0/8", "2001:db8::/32"]), Tenant("default", "Default", true)]);
    assert(store.load() == [Tenant("acme", "Acme Corp", false, ["10.0.0.0/8", "2001:db8::/32"]), Tenant("default", "Default", true)]);
    write(path, `{"tenants":[{"name":"old","label":"","active":true}]}`); // ohne Netzliste
    assert(store.load() == [Tenant("old", "", true)]);
    write(path, `{"tenants":[{"name":"x","label":"","active":true,"networks":["nonsense"]}]}`);
    assertThrown(store.load());

    write(path, `{"tenants":[{"name":"../x","label":"","active":true}]}`);
    assertThrown(store.load());
    write(path, "{broken");
    assertThrown(store.load());
}
