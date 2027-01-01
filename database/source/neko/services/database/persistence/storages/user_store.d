module neko.services.database.persistence.storages.user_store;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;
version (unittest) import neko.services.database;
import std.conv : octal;
import std.file : exists, mkdirRecurse, readText, rename, setAttributes;
import std.path : dirName;
import std.stdio : File;
import vibe.data.json : Json, parseJsonString;

@safe:

/// Ausgehender Adapter: Benutzer als JSON-Datei. Sie liegt getrennt vom Anweisungsprotokoll, damit Passwort-Hashes
/// nicht in Checkpoints oder Sicherungen der Daten landen, und ist nur für den Besitzer lesbar.
/// Eine beschädigte Datei bricht den Start ab, statt die Benutzer stillschweigend zu verlieren.
final class BlobUserStore : IUserStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    HdbUser[] load() {
        HdbUser[] users;
        if (!blobs.exists(path))
            return users;
        // Benutzer aus der Zeit vor den Mandanten gehören zu default
        // Benutzer ohne Tabellenfreigaben stammen aus der Zeit vor RBAC
        foreach (j; parseJsonString(blobs.getText(path))["users"].byValue) {
            TableGrant[] grants;
            if (j["grants"].type != Json.Type.undefined)
                foreach (g; j["grants"].byValue)
                    grants ~= TableGrant(g["table"].get!string, g["role"].get!string);
            users ~= HdbUser(j["name"].get!string, j["passwordHash"].get!string,
                j["role"].get!string, j["active"].get!bool,
                j["tenant"].type == Json.Type.undefined ? defaultTenant : j["tenant"].get!string, grants);
        }
        return users;
    }

    void save(HdbUser[] users) {
        auto list = Json.emptyArray;
        foreach (u; users) {
            auto j = Json.emptyObject;
            j["name"] = u.name;
            j["passwordHash"] = u.passwordHash;
            j["role"] = u.role;
            j["active"] = u.active;
            j["tenant"] = u.tenant;
            auto grants = Json.emptyArray;
            foreach (g; u.grants) {
                auto gj = Json.emptyObject;
                gj["table"] = g.table;
                gj["role"] = g.role;
                grants ~= gj;
            }
            j["grants"] = grants;
            list ~= j;
        }
        auto document = Json.emptyObject;
        document["users"] = list;

        blobs.putText(path, document.toPrettyString());
    }
}

unittest {
    import std.file : getAttributes, remove, tempDir, write;
    import std.exception : assertThrown;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    auto path = buildPath(tempDir, "hdb-users-" ~ randomUUID().toString ~ ".json");
    scope (exit)
        if (exists(path))
            remove(path);

    auto store = new BlobUserStore(path);
    assert(store.load().length == 0);
    auto saved = [HdbUser("a", "hash", "editor", false),
        HdbUser("a", "h2", "", true, "acme", [TableGrant("orders", "viewer"), TableGrant("orders", "clerk")])];
    store.save(saved);
    assert(store.load() == saved);
    assert((getAttributes(path) & octal!777) == octal!600);

    // Altbestand ohne Mandant
    write(path, `{"users":[{"name":"old","passwordHash":"x","role":"admin","active":true}]}`);
    assert(store.load() == [HdbUser("old", "x", "admin", true, defaultTenant)]);

    write(path, "{broken");
    assertThrown(store.load());
}

/// Ausgehender Adapter: eigene Rollen aller Bereiche als JSON-Datei. Vordefinierte Rollen stehen nicht darin.
/// Eine beschädigte Datei oder ein unbekanntes Recht bricht den Start ab.
final class BlobRoleStore : IRoleStore {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    RoleDef[] load() {
        RoleDef[] roles;
        if (!blobs.exists(path))
            return roles;
        foreach (j; parseJsonString(blobs.getText(path))["roles"].byValue) {
            string[] permissions;
            foreach (p; j["permissions"].byValue)
                permissions ~= p.get!string;
            roles ~= RoleDef(j["tenant"].get!string, validRoleName(j["name"].get!string), j["description"].get!string,
                PermissionSet.parse(permissions), false);
        }
        return roles;
    }

    void save(RoleDef[] roles) {
        auto list = Json.emptyArray;
        foreach (r; roles) {
            auto j = Json.emptyObject;
            j["tenant"] = r.tenant;
            j["name"] = r.name;
            j["description"] = r.description;
            auto permissions = Json.emptyArray;
            foreach (n; r.permissions.names)
                permissions ~= Json(n);
            j["permissions"] = permissions;
            list ~= j;
        }
        auto document = Json.emptyObject;
        document["roles"] = list;
        blobs.putText(path, document.toPrettyString());
    }
}

unittest {
    import std.exception : assertThrown;
    import std.file : remove, tempDir, write;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    auto path = buildPath(tempDir, "hdb-roles-" ~ randomUUID().toString ~ ".json");
    scope (exit)
        if (exists(path))
            remove(path);
    auto store = new BlobRoleStore(path);
    assert(store.load().length == 0);
    auto roles = [RoleDef("acme", "clerk", "Enters orders", PermissionSet.of(Permission.select, Permission.insert), false),
        RoleDef("system", "ops", "", PermissionSet.of(Permission.viewTenants), false)];
    store.save(roles);
    assert(store.load() == roles);
    write(path, `{"roles":[{"tenant":"a","name":"x","description":"","permissions":["root"]}]}`);
    assertThrown(store.load());
}
