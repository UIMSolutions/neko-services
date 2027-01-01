module neko.services.database.persistence.storages.tenant_storage;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;
version (unittest) import neko.services.database;
import std.exception : enforce;
import std.file : mkdirRecurse, rename, rmdirRecurse;
static import std.file;
import std.path : buildPath;

@safe:

/// Ausgehender Adapter: ein Verzeichnis je Mandant unter `root`:
///   <root>/<mandant>/tables/file   Tabellen mit Speicher FILE
///   <root>/<mandant>/tables/json   Tabellen mit Speicher JSON
///   <root>/<mandant>/tables/binary Tabellen mit Speicher BINARY
///   <root>/<mandant>/tables/bson   Tabellen mit Speicher BSON
///   <root>/<mandant>/hdb.log       Anweisungsprotokoll
///   <root>/<mandant>/backups       Sicherungen und Zeitplan
///   <root>/<mandant>/replication.json  Quelle, falls der Mandant ein Ziel ist (Rechte 0600)
/// Der Name wird vor jedem Pfad geprüft: er kann nie aus `root` herausführen.
final class BlobTenantStorage : ITenantStorage {
    private string root;
    private IBlobStore blobs;

    this(string root, IBlobStore blobs = null) {
        this.root = root;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    TenantStorage open(string tenant) {
        return storageIn(scopeFor(tenant));
    }

    /// Use the same validated tenant root for SQL and optional local model snapshots.
    ScopedBlobStore scopeFor(string tenant) {
        return new ScopedBlobStore(blobs, directoryOf(tenant));
    }

    bool exists(string tenant) {
        return blobs.hasTree(directoryOf(tenant));
    }

    void purge(string tenant) {
        blobs.removeTree(directoryOf(tenant));
    }

    private string directoryOf(string tenant) {
        enforce(validTenantName(tenant) == tenant && tenant != systemTenant, "Invalid tenant: " ~ tenant);
        return buildPath(root, tenant);
    }
}

/// Ablage einer Datenbank im Verzeichnis `dir`, im Aufbau oben. Die eingebettete Datenbank nutzt denselben Aufbau:
/// ihr Verzeichnis lässt sich als Mandant in einen Server übernehmen und umgekehrt.
TenantStorage storageIn(string dir) {
    return storageIn(new ScopedBlobStore(new FileBlobStore, dir));
}

/// ditto, in any storage; `blobs` is the view of this one database.
TenantStorage storageIn(IBlobStore blobs) {
    return TenantStorage(
        new RoutingTableRepository(new MemoryTableRepository,
            new FileTableRepository("tables/file", blobs), new JsonTableRepository("tables/json", blobs),
            new BinaryTableRepository("tables/binary", blobs), new BsonTableRepository("tables/bson", blobs)),
        new BlobStatementLog("hdb.log", blobs),
        new BlobBackupStore("backups", blobs),
        new BlobReplicationConfigStore("replication.json", blobs));
}

/// Umstellung auf Mandanten: Daten aus der Zeit vor den Mandanten (Tabellen, Protokoll, Sicherungen an den
/// bisherigen Orten) ziehen in den Mandanten default. Läuft nur, wenn es dessen Verzeichnis noch nicht gibt;
/// verschoben wird, nicht kopiert, damit nichts doppelt existiert. Gibt true zurück, wenn etwas verschoben wurde.
bool migrateLegacyData(string root, string tablesDir, string logFile, string backupDir) {
    auto target = buildPath(root, defaultTenant);
    if (std.file.exists(target))
        return false;
    bool moved;
    void move(string from, string to) {
        if (!std.file.exists(from))
            return;
        if (!std.file.exists(target))
            mkdirRecurse(target);
        rename(from, to);
        moved = true;
    }

    move(tablesDir, buildPath(target, "tables"));
    move(logFile, buildPath(target, "hdb.log"));
    move(backupDir, buildPath(target, "backups"));
    return moved;
}

unittest {
    import std.exception : assertThrown;
    import std.file : readText, tempDir, write;
    import std.uuid : randomUUID;

    auto base = buildPath(tempDir, "hdb-tenant-storage-" ~ randomUUID().toString);
    scope (exit)
        if (std.file.exists(base))
            rmdirRecurse(base);

    // Altbestand an den bisherigen Orten
    mkdirRecurse(buildPath(base, "tables", "file"));
    mkdirRecurse(buildPath(base, "backups"));
    write(buildPath(base, "hdb.log"), "CREATE TABLE t (k INTEGER)\nINSERT INTO t VALUES (7)\n");
    write(buildPath(base, "backups", "schedule.json"), "{}");

    auto root = buildPath(base, "tenants");
    assert(migrateLegacyData(root, buildPath(base, "tables"), buildPath(base, "hdb.log"), buildPath(base, "backups")));
    assert(!std.file.exists(buildPath(base, "hdb.log")) && !std.file.exists(buildPath(base, "tables")));
    assert(readText(buildPath(root, "default", "hdb.log")).length);
    assert(std.file.exists(buildPath(root, "default", "backups", "schedule.json")));
    // Ein zweiter Lauf ändert nichts
    assert(!migrateLegacyData(root, buildPath(base, "tables"), buildPath(base, "hdb.log"), buildPath(base, "backups")));

    // Die verschobenen Daten gehören jetzt zum Mandanten default
    auto storage = new BlobTenantStorage(root);
    assert(storage.exists("default") && !storage.exists("acme"));
    auto parts = storage.open("default");
    auto core = new SqlService(parts.tables, parts.log);
    core.recover();
    assert(core.execute("SELECT k FROM t").rows[0][0].get!long == 7);

    // Ein neuer Mandant beginnt leer und hat sein eigenes Verzeichnis
    auto acme = storage.open("acme");
    auto acmeCore = new SqlService(acme.tables, acme.log);
    acmeCore.recover();
    assert(acmeCore.listTables().length == 0);
    acmeCore.execute("CREATE TABLE a (k INTEGER)");
    assert(storage.exists("acme"));
    storage.purge("acme");
    assert(!storage.exists("acme") && storage.exists("default"));

    assertThrown(storage.scopeFor("../default"));
    assertThrown(storage.scopeFor("system"));
    assertThrown(storage.open("../default"));
    assertThrown(storage.open("system"));
    assertThrown(storage.purge("Default"));

    // Ohne Altbestand legt die Umstellung nichts an
    auto fresh = buildPath(base, "fresh");
    assert(!migrateLegacyData(fresh, buildPath(base, "none"), buildPath(base, "none.log"), buildPath(base, "nob")));
    assert(!std.file.exists(buildPath(fresh, "default")));
}
