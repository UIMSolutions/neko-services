/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Builds everything behind the ports from the configuration.
module neko.services.database.composition.container;

import neko.services.database.base;
import neko.services.database.application.services.models : ModelService;
import neko.services.database.composition.model_repository : TenantModelRepository;
import neko.services.database.application;
import neko.services.database.application.services.exchange : ExchangeService;
import neko.services.database.application.services.health : HealthService;
import neko.services.database.domain;
import neko.services.database.domain.services.about : productVersion;
import neko.services.database.infrastructure;
import neko.services.database.infrastructure.configuration : DatabaseConfig;
import neko.services.database.infrastructure.workers : PeriodicJob, Workers;
import neko.services.database.persistence;
import neko.services.database.persistence.mappers : exchangeFormats;
import neko.services.database.persistence.storages.blobs;
import neko.services.database.ports;
import neko.services.database.presentation.http.gate : currentClientAddress, currentPrincipal;
import neko.services.database.presentation.rest.cloud : CloudUseCases;
import core.time : hours, seconds;
import std.exception : enforce;
import vibe.core.log : logInfo, logWarn;

@safe:

final class DatabaseContainer {
    DatabaseConfig config;
    ServerMode mode;
    IBlobStore storage;
    LogService logs;
    AccessService sessions; /// without audit: for the gate in front of all routes
    ISqlUseCase sql;
    IAccessUseCase access;
    IBackupUseCase backups;
    ITenantUseCase tenants;
    IReplicationUseCase replication;
    IExchangeUseCase exchange;
    IHealthUseCase health;
    CloudUseCases cloud;

    private CloudServices services;
    private TenantDatabases databases;
    private TenantRegistry registry;
    private ApplicationLogCapture capture;
    private Workers workers;
    private string serverScope;

    this(DatabaseConfig config, ServerMode mode) {
        enforce(mode != ServerMode.gateway, "The gateway has no data of its own");
        this.config = config;
        this.mode = mode;
        immutable single = mode != ServerMode.multi;
        openStorage();
        scope (failure)
            storage.close();
        if (storage.kind != "file")
            useLogicalKeys(this.config);
        config = this.config;

        // One database for each tenant below tenantsDir. Data from before there were tenants moves to the tenant default
        immutable migrated = storage.kind == "file"
            && migrateLegacyData(config.tenantsDir, config.tablesDir, config.dataFile, config.backupDir);
        registry = new TenantRegistry(new BlobTenantStore(config.tenantsFile, storage));

        // Logs: audit, application, events. The application log belongs to the area of the server
        serverScope = single ? defaultTenant : systemTenant;
        logs = new LogService(new BlobLogStore(config.logDir, storage), new BlobLogSettingsStore(config.logSettingsFile, storage),
            serverScope, (string s) => s == systemTenant || registry.has(s));
        if (migrated)
            logs.event(serverScope, "server", LogSeverity.info, "Data from before tenants moved to the tenant " ~ defaultTenant);

        auto userStore = new BlobUserStore(config.usersFile, storage);
        auto knownUsers = userStore.load();
        immutable firstStart = registry.all().length == 0 && knownUsers.length == 0;
        immutable legacyUsers = knownUsers.canFind!(u => u.tenant == defaultTenant);
        if (!registry.has(defaultTenant) && (firstStart || migrated || legacyUsers || single))
            registry.put(Tenant(defaultTenant, "Default", true));
        if (single) {
            auto others = registry.all().filter!(t => t.name != defaultTenant).map!(t => t.name).array;
            enforce(others.length == 0, "HDB_MODE=" ~ modeName(mode) ~ " needs a storage with only the tenant '" ~ defaultTenant
                    ~ "', but there are also: " ~ others.join(", ") ~ ". Move or delete these tenants first, or run with HDB_MODE=multi.");
        }

        auto crypto = new OpensslCredentialCrypto;
        sessions = new AccessService(userStore, crypto, null, &registry.isActive, new BlobRoleStore(config.rolesFile, storage),
            null, &registry.networks);
        if (mode != ServerMode.desktop) // the desktop has no login, so it needs no account
            bootstrapUsers(single);

        // Core: one database for each tenant, replication between servers
        Principal delegate() @safe principalOf = () => currentPrincipal();
        string delegate() @safe addressOf = () => currentClientAddress();
        auto tenantStorage = new BlobTenantStorage(config.tenantsDir, storage);
        databases = new TenantDatabases(tenantStorage, principalOf, new HttpReplicationClient(config.replicationHostList),
            cast(size_t) config.replicationRetain);
        foreach (t; registry.all())
            databases.open(t.name);
        databases.events = logs;
        auto tenantService = new TenantService(registry, sessions, databases, tenantStorage);

        // Audit: every action is recorded the same way, whichever adapter it comes from
        auto audited = new AuditedDatabases(databases, databases, databases, logs, principalOf, addressOf);
        access = new AuditedAccess(sessions, logs, principalOf, addressOf);
        tenants = new AuditedTenants(tenantService, logs, addressOf);
        backups = audited;
        replication = audited;

        // Cloud functions. Their SQL core wraps the audited one: all adapters get it and are measured by it
        CloudDependencies deps;
        deps.sql = audited;
        deps.backups = backups;
        deps.access = access;
        deps.tenants = tenantService;
        deps.crypto = crypto;
        deps.repository = new CloudRepository(new BlobCloudStateStore(config.cloudFile, storage));
        deps.monitoring = new MemoryMonitoringStore;
        deps.catalog = new DataProductCatalog(config.dataProductsDir);
        deps.current = principalOf;
        deps.audit = CloudAudit(logs, addressOf);
        deps.region = config.region;
        services = new CloudServices(deps);
        sql = services.sql;
        import neko.services.database.composition.model_routes : ModelBinding, ModelRouter, ModelKind;
        import std.traits : EnumMembers;
        auto localModels = new TenantModelRepository(tenantStorage, &databases.requireModelWriter);
        ModelBinding[] bindings;
        foreach (kind; EnumMembers!ModelKind)
            bindings ~= ModelBinding(kind, localModels);
        cloud.models = new ModelService(new ModelRouter(bindings),
            &registry.isActive, deps.audit);
        cloud.instances = services.instances;
        cloud.workloads = services.workloads;
        cloud.monitoring = services.monitoring;
        cloud.advisors = services.advisors;
        cloud.views = services.views;
        cloud.bindings = services.bindings;
        cloud.products = services.products;
        cloud.assistant = services.assistant;
        cloud.publicUrl = config.publicUrl;

        exchange = new ExchangeService(sql, exchangeFormats);
        health = new HealthService(storage, modeName(mode), productVersion);
    }

    /// Starts the log capture and the periodic jobs; they need the event loop.
    void start() {
        capture = new ApplicationLogCapture(logs);
        capture.start();
        workers = new Workers;
        workers.schedule(PeriodicJob("Scheduled backup", config.backupTickSeconds.seconds, () {
                auto e = databases.tick();
                return e.length ? [e] : null;
            }));
        workers.schedule(PeriodicJob("Replication", 1.seconds, () => databases.replicationTick()));
        workers.schedule(PeriodicJob("Log retention", 1.hours, () {
                logs.maintain();
                return cast(string[]) null;
            }, true));
        workers.schedule(PeriodicJob("Monitoring samples", config.monitorTickSeconds.seconds, () {
                services.sql.sample(databases);
                return cast(string[]) null;
            }));
        logs.event(serverScope, "server", LogSeverity.info, "Server started (mode " ~ modeName(mode) ~ ", storage "
                ~ storage.kind ~ ", " ~ registry.all().length.to!string ~ " tenants)");
    }

    void stop() {
        if (workers !is null)
            workers.stop();
        workers = null;
        logs.event(serverScope, "server", LogSeverity.info, "Server stopped");
        if (capture !is null)
            capture.stop();
        capture = null;
        storage.close();
    }

    private void openStorage() {
        BlobStoreOptions o;
        o.kind = config.storageKind;
        o.directory = dirName(config.tenantsFile);
        o.sqliteFile = config.sqliteFile;
        o.postgresUrl = config.postgresUrl;
        o.mongoUri = config.mongodbUri;
        o.mongoDatabase = config.mongodbDatabase;
        storage = openBlobStore(o);
        scope (failure)
            storage.close();
        storage.claim(); // a second server on the same data would overwrite it
        storage.ping();
        if (storage.kind == "memory")
            logWarn("The storage is the memory: all data ends with this process. Set HDB_STORAGE to file, sqlite, postgres or mongodb to keep it.");
    }

    private void bootstrapUsers(bool single) {
        void announce(string tenant, string name, string generated) {
            if (generated.length == 0)
                return;
            logs.event(serverScope, "server", LogSeverity.warning, "Initial administrator '" ~ name ~ "' created in tenant '"
                    ~ tenant ~ "' with a generated password");
            tell("First start: user '" ~ name ~ "' in tenant '" ~ tenant ~ "' has the password " ~ generated
                    ~ "  Change it at /admin/account.");
        }

        void create(string tenant, string name, string password, string variable) {
            try
                announce(tenant, name, sessions.bootstrap(tenant, name, password));
            catch (Exception e)
                throw new Exception(variable ~ ": " ~ e.msg, e);
        }

        if (registry.has(defaultTenant))
            create(defaultTenant, config.adminUser, config.adminPassword, "HDB_ADMIN_PASSWORD");
        if (single)
            sessions.restrictTo(defaultTenant);
        else
            create(systemTenant, config.systemAdminUser, config.systemAdminPassword, "HDB_SYSTEM_ADMIN_PASSWORD");
    }

    /// Past the logger: the logger also feeds the application log, and a password has no place there.
    private static void tell(string line) @trusted {
        import std.stdio : stderr;

        stderr.writeln(line);
        stderr.flush();
    }
}

/// In a database the names of the entries must not depend on a directory of this computer: the next server may have another.
private void useLogicalKeys(ref DatabaseConfig c) {
    immutable prefix = c.dataDir ~ "/";
    if (c.dataDir.length)
        foreach (key; (() @trusted => [&c.tenantsDir, &c.tenantsFile, &c.usersFile, &c.rolesFile, &c.logDir, &c.logSettingsFile, &c.cloudFile])())
            if (startsWith(*key, prefix))
                *key = "data/" ~ (*key)[prefix.length .. $];
}

unittest {
    DatabaseConfig c;
    immutable usual = c.tenantsDir;
    c.dataDir = "/var/lib/hdb";
    c.moveData(c.dataDir);
    assert(c.tenantsDir != usual);
    useLogicalKeys(c);
    assert(c.tenantsDir == usual);
}
