/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Typed configuration of the programs.
///
/// Order (later sources win):
///   1. defaults in the code (`DatabaseConfig.init`)
///   2. `config/default.json` (or the file named by `HDB_CONFIG`)
///   3. environment variables: `HDB_` and the name (`HDB_PORT`, `HDB_STORAGE`, `HDB_TENANTS_DIR`), or the bare name
///      (`PORT`, `STORAGE`, `TENANTS_DIR`); the one with the prefix wins
///   4. `VCAP_SERVICES`: credentials of the service with the name or tag `hdb-config`; a bound PostgreSQL or MongoDB
///      becomes the storage if no other one is chosen
///
/// The keys in JSON and VCAP_SERVICES are the names of the environment variables in camelCase (`tenantsDir`).
module neko.services.database.infrastructure.configuration;

import std.algorithm : canFind, map;
import std.array : array, split;
import std.conv : to;
import std.file : exists, readText;
import std.process : environment;
import std.string : strip, toUpper;
import std.uni : isUpper, toLower;
import vibe.data.json : Json, parseJsonString;

@safe:

/// A setting that may be left open: then the program decides from the other settings.
enum Switch {
    automatic,
    off,
    on
}

/// Alle Einstellungen des Servers an einer Stelle.
struct DatabaseConfig {
    // HTTP
    string host = "127.0.0.1"; // 0.0.0.0: reachable from outside, as containers need it
    ushort port = 8080; // 0: any free one
    Switch httpEnabled; // automatic: on without HTTPS
    Switch httpsEnabled; // automatic: on with a certificate
    ushort httpsPort; // 0: 8443 next to HTTP, otherwise `port`
    ulong maxRequestMb = 256;
    string mode; // multi, single, desktop, gateway (empty: multi)
    string trustedProxies;
    string frontendDir; // optional Fiori frontend, served at /ui5
    string unixSocket;
    string tlsCertFile, tlsKeyFile; // PEM; needed for HTTPS
    string defaultLanguage = "en"; // en, de, fr or ja
    long shutdownDelaySeconds = 0; // after SIGTERM: time for the load balancer to notice "not ready"
    long shutdownGraceSeconds = 10; // then: time for the running requests

    // Storage: memory, file, sqlite, postgres or mongodb. Empty: memory, or file if `tenantsFile` exists
    string storage;
    string sqliteFile = "data/hdb.db";
    string postgresUrl; // postgresql://user:password@host/database
    string mongodbUri; // mongodb://user:password@host/
    string mongodbDatabase = "neko_database";

    // Paths, or keys if the storage is no file system
    string dataDir; // instead of `data/` in all paths below
    string tenantsDir = "data/tenants";
    string tenantsFile = "data/hdb-tenants.json";
    string usersFile = "data/hdb-users.json";
    string rolesFile = "data/hdb-roles.json";
    string logDir = "data/logs";
    string logSettingsFile = "data/hdb-logs.json";
    string cloudFile = "data/hdb-cloud.json";
    string gatewayConfig = "data/hdb-gateway.json";
    // Altbestand vor den Mandanten
    string tablesDir = "data/tables";
    string dataFile = "data/hdb.log";
    string backupDir = "data/backups";

    // Erste Anmeldung
    string adminUser = "admin";
    string adminPassword;
    string systemAdminUser = "sysadmin";
    string systemAdminPassword;

    // Hintergrundaufgaben
    long backupTickSeconds = 60;
    long monitorTickSeconds = 60;
    long replicationRetain = 10_000;
    string replicationAllowedHosts;
    long gatewayConnectSeconds = 5;
    long gatewayReadSeconds = 300;

    // Cloud-Funktionen (HANA-Cloud-ähnlich)
    string region = "local";
    string publicUrl; // öffentliche Adresse für Zugangsdaten von Bindungen; leer: aus der Anfrage
    string dataProductsDir = "data/dataproducts"; // freigegebene Datenprodukte (*.json)

    /// Moves every path below `data/` to another directory.
    void moveData(string directory) {
        import std.path : buildPath;

        foreach (i, ref field; this.tupleof)
            static if (is(typeof(field) == string))
                if (field.length > 5 && field[0 .. 5] == "data/")
                    field = buildPath(directory, field[5 .. $]);
    }

    /// The chosen storage. Without a choice nothing is kept, unless there is a database from an earlier run: starting
    /// empty next to it would look like a loss of data.
    string storageKind() const {
        if (storage.length)
            return storage;
        return exists(tenantsFile) || exists(tablesDir) || exists(dataFile) ? "file" : "memory";
    }

    bool usesHttps() const {
        return httpsEnabled == Switch.automatic ? tlsCertFile.length > 0 : httpsEnabled == Switch.on;
    }

    bool usesHttp() const {
        return httpEnabled == Switch.automatic ? !usesHttps : httpEnabled == Switch.on;
    }

    /// Where HTTPS listens. 0: any free port.
    ushort httpsListenPort() const {
        return httpsPort ? httpsPort : usesHttp && port ? 8443 : port;
    }

    /// Stops a start that would fail later; names the variable.
    void validate() const {
        void check(bool ok, lazy string message) {
            if (!ok)
                throw new Exception(message);
        }

        check(["", "memory", "file", "sqlite", "postgres", "mongodb"].canFind(storage),
            "HDB_STORAGE: unknown storage '" ~ storage ~ "', expected memory, file, sqlite, postgres or mongodb");
        check(storage != "postgres" || postgresUrl.length, "HDB_POSTGRES_URL is needed for the storage postgres");
        check(storage != "mongodb" || mongodbUri.length, "HDB_MONGODB_URI is needed for the storage mongodb");
        check((tlsCertFile.length > 0) == (tlsKeyFile.length > 0), "HDB_TLS_CERT_FILE and HDB_TLS_KEY_FILE belong together");
        check(!usesHttps || tlsCertFile.length, "HDB_HTTPS_ENABLED: HTTPS needs HDB_TLS_CERT_FILE and HDB_TLS_KEY_FILE");
        check(usesHttp || usesHttps || (unixSocket.length && !["desktop", "gateway"].canFind(mode)),
            "HDB_HTTP_ENABLED and HDB_HTTPS_ENABLED: both are off and there is no HDB_UNIX_SOCKET, so nobody could reach the server");
        check(!usesHttp || !usesHttps || port == 0 || port != httpsListenPort,
            "HDB_HTTPS_PORT: must differ from HDB_PORT, the port of HTTP");
        check(["en", "de", "fr", "ja"].canFind(defaultLanguage), "HDB_DEFAULT_LANGUAGE: expected en, de, fr or ja");
        check(maxRequestMb >= 1 && maxRequestMb <= 4096, "HDB_MAX_REQUEST_MB: expected 1 to 4096");
        check(shutdownDelaySeconds >= 0 && shutdownDelaySeconds <= 600, "HDB_SHUTDOWN_DELAY_SECONDS: expected 0 to 600");
        check(shutdownGraceSeconds >= 0 && shutdownGraceSeconds <= 600, "HDB_SHUTDOWN_GRACE_SECONDS: expected 0 to 600");
        check(backupTickSeconds >= 1, "HDB_BACKUP_TICK_SECONDS: expected 1 or more");
        check(monitorTickSeconds >= 1, "HDB_MONITOR_TICK_SECONDS: expected 1 or more");
    }

    string[] trustedProxyList() const {
        return trustedProxies.split(",").map!(s => s.strip).array;
    }

    string[] replicationHostList() const {
        return replicationAllowedHosts.split(",").map!(s => s.strip).array;
    }
}

/// Lädt die Konfiguration aus allen Quellen. `env` und `file` lassen sich für Tests ersetzen.
/// `adjust`: what a program fixes itself, before the settings are checked.
DatabaseConfig loadConfig(string delegate(string) @safe env = null, string file = "",
    void function(ref DatabaseConfig) @safe adjust = null) {
    if (env is null)
        env = (string k) @safe => environment.get(k, null);
    DatabaseConfig c;
    auto path = file.length ? file : (env("HDB_CONFIG").length ? env("HDB_CONFIG") : "config/default.json");
    if (exists(path))
        apply(c, parseJsonString(readText(path)));
    foreach (i, ref field; c.tupleof) {
        enum key = __traits(identifier, DatabaseConfig.tupleof[i]);
        auto name = "HDB_" ~ envName(key);
        auto value = env(name);
        if (value.length == 0) {
            name = envName(key);
            value = env(name);
        }
        if (value.length)
            try
                assign(field, value);
            catch (Exception)
                throw new Exception(name ~ ": '" ~ value ~ "' is not a valid value");
    }
    if (env("VCAP_APPLICATION").length && env("HDB_HOST").length == 0)
        c.host = "0.0.0.0"; // Cloud Foundry routes to the container address
    auto vcap = env("VCAP_SERVICES");
    if (vcap.length) {
        auto services = parseJsonString(vcap);
        apply(c, vcapCredentials(services, "hdb-config"));
        bindDatabase(c, services);
    }
    if (c.dataDir.length)
        c.moveData(c.dataDir);
    if (adjust !is null)
        adjust(c);
    c.validate();
    return c;
}

/// A bound database service fills the address that is still empty, and is the storage if none is chosen.
private void bindDatabase(ref DatabaseConfig c, Json services) {
    static string uriOf(Json credentials) {
        foreach (key; ["uri", "url", "connectionstring", "connection_string"])
            if (credentials[key].type == Json.Type.string)
                return credentials[key].get!string;
        return "";
    }

    string postgres, mongo;
    foreach (name; ["postgresql-db", "postgresql", "postgres"])
        if (postgres.length == 0)
            postgres = uriOf(vcapCredentials(services, name));
    foreach (name; ["mongodb", "mongo"])
        if (mongo.length == 0)
            mongo = uriOf(vcapCredentials(services, name));
    if (c.postgresUrl.length == 0)
        c.postgresUrl = postgres;
    if (c.mongodbUri.length == 0)
        c.mongodbUri = mongo;
    if (c.storage.length == 0 && (postgres.length || mongo.length))
        c.storage = postgres.length ? "postgres" : "mongodb";
}

/// `backupTickSeconds` → `BACKUP_TICK_SECONDS`
string envName(string key) pure {
    string r;
    foreach (ch; key) {
        if (isUpper(ch) && r.length)
            r ~= '_';
        r ~= ch;
    }
    return r.toUpper;
}

/// Zugangsdaten des Dienstes mit Name, Instanzname oder Tag `name` aus VCAP_SERVICES.
Json vcapCredentials(Json vcap, string name) {
    if (vcap.type != Json.Type.object)
        return Json.emptyObject;
    foreach (label, services; vcap.get!(Json[string])) {
        if (services.type != Json.Type.array)
            continue;
        foreach (svc; services.get!(Json[])) {
            bool hit = label == name || svc["name"].opt!string == name || svc["instance_name"].opt!string == name;
            if (!hit && svc["tags"].type == Json.Type.array)
                foreach (t; svc["tags"].get!(Json[]))
                    if (t.opt!string == name)
                        hit = true;
            if (hit && svc["credentials"].type == Json.Type.object)
                return svc["credentials"];
        }
    }
    return Json.emptyObject;
}

private void apply(ref DatabaseConfig c, Json j) {
    if (j.type != Json.Type.object)
        return;
    foreach (i, ref field; c.tupleof) {
        enum key = __traits(identifier, DatabaseConfig.tupleof[i]);
        auto v = j[key];
        if (v.type == Json.Type.undefined || v.type == Json.Type.null_)
            continue;
        auto value = v.type == Json.Type.string ? v.get!string : v.toString;
        try
            assign(field, value);
        catch (Exception)
            throw new Exception(key ~ " (HDB_" ~ envName(key) ~ "): '" ~ value ~ "' is not a valid value");
    }
}

private void assign(T)(ref T field, string value) {
    static if (is(T == string))
        field = value;
    else static if (is(T == string[]))
        field = value.split(",").map!(s => s.strip).array;
    else static if (is(T == Switch)) {
        immutable v = value.strip.toLower;
        if (["1", "true", "yes", "on"].canFind(v))
            field = Switch.on;
        else if (["0", "false", "no", "off"].canFind(v))
            field = Switch.off;
        else if (v.length == 0 || v == "automatic")
            field = Switch.automatic;
        else
            throw new Exception("expected true or false");
    }
    else
        field = value.strip.to!T;
}

unittest {
    assert(envName("backupTickSeconds") == "BACKUP_TICK_SECONDS");
    assert(envName("port") == "PORT");
    string[string] e = [
        "PORT": "9090", "TENANTS_DIR": "/var/hdb",
        "VCAP_SERVICES": `{"user-provided":[{"name":"hdb-config","credentials":{"region":"us10","dataProductsDir":"/shares"}}]}`
    ];
    auto c = loadConfig((string k) @safe => k in e ? e[k] : null, "does-not-exist.json");
    assert(c.port == 9090 && c.tenantsDir == "/var/hdb");
    assert(c.region == "us10" && c.dataProductsDir == "/shares");
    assert(c.usersFile == "data/hdb-users.json");
}

unittest {
    import std.exception : collectExceptionMsg;

    DatabaseConfig load(string[string] e) @safe {
        return loadConfig((string k) @safe => e.get(k, null), "does-not-exist.json");
    }

    auto c = load(["HDB_PORT": "1", "PORT": "2", "HDB_MODE": "single"]);
    assert(c.port == 1 && c.mode == "single" && c.host == "127.0.0.1");
    assert(load(["VCAP_APPLICATION": "{}"]).host == "0.0.0.0");
    assert(collectExceptionMsg(load(["HDB_PORT": "x"])) == "HDB_PORT: 'x' is not a valid value");
    assert(collectExceptionMsg(load(["HDB_STORAGE": "floppy"])).canFind("HDB_STORAGE"));
    assert(collectExceptionMsg(load(["HDB_STORAGE": "postgres"])).canFind("HDB_POSTGRES_URL"));
    assert(collectExceptionMsg(load(["HDB_TLS_KEY_FILE": "k.pem"])).canFind("HDB_TLS_CERT_FILE"));
    enum bound = `{"postgresql-db":[{"name":"db","credentials":{"uri":"postgres://u:p@h/d"}}]}`;
    c = load(["VCAP_SERVICES": bound]);
    assert(c.storageKind == "postgres" && c.postgresUrl == "postgres://u:p@h/d");
    assert(load(["VCAP_SERVICES": bound, "HDB_STORAGE": "memory"]).storageKind == "memory");
    c.moveData("/var/lib/hdb");
    assert(c.tenantsDir == "/var/lib/hdb/tenants" && c.sqliteFile == "/var/lib/hdb/hdb.db" && c.region == "local");
}

/// HTTP and HTTPS are separate switches.
unittest {
    import std.exception : collectExceptionMsg;

    DatabaseConfig load(string[string] e, bool certificate = true) @safe {
        if (certificate)
            e["HDB_TLS_CERT_FILE"] = e["HDB_TLS_KEY_FILE"] = "x.pem";
        return loadConfig((string k) @safe => e.get(k, null), "does-not-exist.json");
    }

    string refusal(string[string] e, bool certificate = true) @safe {
        return collectExceptionMsg(load(e, certificate));
    }

    auto c = load(null, false);
    assert(c.usesHttp && !c.usesHttps);
    c = load(null);
    assert(!c.usesHttp && c.usesHttps && c.httpsListenPort == 8080, "a certificate alone: HTTPS only, on the port");
    c = load(["HDB_HTTP_ENABLED": "true"]);
    assert(c.usesHttp && c.usesHttps && c.httpsListenPort == 8443);
    c = load(["HDB_HTTP_ENABLED": "on", "HDB_HTTPS_PORT": "9443"]);
    assert(c.httpsListenPort == 9443);
    c = load(["HDB_HTTP_ENABLED": "on", "HDB_PORT": "0"]);
    assert(c.httpsListenPort == 0);
    c = load(["HDB_HTTPS_ENABLED": "true"]);
    assert(!c.usesHttp && c.usesHttps, "HTTP is not opened without being asked for");
    c = load(["HDB_HTTPS_ENABLED": "false"]);
    assert(c.usesHttp && !c.usesHttps, "the certificate may stay");
    c = load(["HDB_HTTP_ENABLED": "false", "HDB_HTTPS_ENABLED": "false", "HDB_UNIX_SOCKET": "/tmp/hdb.sock"]);
    assert(!c.usesHttp && !c.usesHttps);
    assert(refusal(["HDB_HTTP_ENABLED": "false"], false).canFind("HDB_HTTP_ENABLED"));
    assert(refusal(["HDB_HTTP_ENABLED": "false", "HDB_HTTPS_ENABLED": "false"]).canFind("HDB_HTTPS_ENABLED"));
    assert(refusal(["HDB_HTTPS_ENABLED": "true"], false).canFind("HDB_TLS_CERT_FILE"));
    assert(refusal(["HDB_HTTP_ENABLED": "true", "HDB_HTTPS_PORT": "8080"]).canFind("HDB_HTTPS_PORT"));
    assert(refusal(["HDB_HTTP_ENABLED": "maybe"]) == "HDB_HTTP_ENABLED: 'maybe' is not a valid value");
    apply(c, parseJsonString(`{"httpEnabled": true, "httpsEnabled": ""}`));
    assert(c.httpEnabled == Switch.on && c.httpsEnabled == Switch.automatic);
    assert(collectExceptionMsg(apply(c, parseJsonString(`{"httpsEnabled": "x"}`))).canFind("HDB_HTTPS_ENABLED"));
}
