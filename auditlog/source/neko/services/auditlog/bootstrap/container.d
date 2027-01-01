/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.bootstrap.container;

import std.path : buildPath;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;
import neko.services.auditlog.persistence;
import neko.services.auditlog.infrastructure;

@safe:

/// Creates the storage that the configuration names.
IDocumentStorage createStorage(const AuditLogConfig config) {
  switch (config.storage) {
  case "file":
    return new FileDocumentStorage(config.dataDir);
  case "sqlite":
    return new SqliteDocumentStorage(buildPath(config.dataDir, "auditlog.db"));
  case "postgres":
    return new PostgresDocumentStorage(config.databaseUrl);
  case "mongodb":
    return new MongoDocumentStorage(config.databaseUrl, config.mongoDatabase);
  default:
    return new MemoryDocumentStorage();
  }
}

/// Wires domain, application and adapters. Presentation adapters are created by
/// the entry points and see nothing but `ports`.
class Container {
  const AuditLogConfig config;
  IDocumentStorage storage;
  AuditLogPorts ports; /// unguarded; request handlers use ports.forCaller
  IBearerVerifier tokenVerifier; /// null if no external identity provider is configured

  this(const AuditLogConfig config, IDocumentStorage storage = null, IPasswordHasher hasher = null) {
    this.config = config;
    this.storage = storage is null ? createStorage(config) : storage;
    wire(hasher is null ? new ScryptPasswordHasher() : hasher);
  }

  private auto store(TEntity, TMapper)(string collection) {
    return new DocumentTenantStore!(TEntity, typeof(TEntity.id), TMapper)(storage, collection);
  }

  private void wire(IPasswordHasher hasher) {
    auto logs = new AuditLogRepository(store!(AuditLogEntry, AuditLogEntryMapper)(AuditCollections.auditLogs));
    auto policies = new RetentionPolicyRepository(store!(RetentionPolicy, RetentionPolicyMapper)(AuditCollections.retentionPolicies));
    auto configs = new AuditConfigRepository(store!(AuditConfig, AuditConfigMapper)(AuditCollections.auditConfigs));
    auto jobs = new ExportJobRepository(store!(ExportJob, ExportJobMapper)(AuditCollections.exportJobs));
    auto events = new SecurityEventRepository(store!(SecurityEvent, SecurityEventMapper)(AuditCollections.securityEvents));
    auto accesses = new DataAccessLogRepository(store!(DataAccessLog, DataAccessLogMapper)(AuditCollections.dataAccessLogs));
    auto changes = new ConfigChangeLogRepository(store!(ConfigChangeLog, ConfigChangeLogMapper)(AuditCollections.configChangeLogs));
    auto users = new AuditUserRepository(store!(AuditUser, FieldMapper!AuditUser)(AuditCollections.users));
    auto roles = new AuditRoleRepository(store!(AuditRole, FieldMapper!AuditRole)(AuditCollections.roles));
    auto sessions = new AuditSessionRepository(store!(AuditSession, FieldMapper!AuditSession)(AuditCollections.sessions));
    auto tenants = new AuditTenantRepository(storage);
    auto archive = new RecordArchive(storage);
    auto publisher = new LogEventPublisher();
    auto enforcer = new RetentionEnforcer(logs, policies, events, accesses, changes);

    if (config.jwtPublicKey.length)
      tokenVerifier = new JwtVerifier(config.jwtPublicKey, config.jwtIssuer, config.jwtAudience);

    ports.writeAuditLog = new WriteAuditLogUseCase(logs, configs, publisher);
    ports.retrieveAuditLogs = new RetrieveAuditLogsUseCase(logs);
    ports.browseRecords = new BrowseAuditRecordsUseCase(events, accesses, changes);
    ports.manageRetention = new ManageRetentionUseCase(policies);
    ports.enforceRetention = new EnforceRetentionUseCase(enforcer, publisher);
    ports.manageAuditConfig = new ManageAuditConfigUseCase(configs);
    ports.manageExports = new ManageExportsUseCase(jobs, logs, publisher);
    ports.writeSecurityEvent = new WriteSecurityEventUseCase(logs, events, configs);
    ports.writeDataAccessLog = new WriteDataAccessLogUseCase(logs, accesses, configs);
    ports.writeConfigChange = new WriteConfigChangeUseCase(logs, changes, configs);
    ports.statistics = new AuditStatisticsService(logs, events, accesses, changes, policies, jobs, enforcer);

    ports.authenticate = new AuthenticateUseCase(users, roles, sessions, tenants, hasher, new RandomTokenGenerator(),
      ports.writeSecurityEvent, config.defaultTenant, config.sessionHours * 3600L);
    ports.manageUsers = new ManageUsersUseCase(users, roles, sessions, hasher);
    auto manageTenants = new ManageTenantsUseCase(tenants, ports.authenticate, config.defaultTenant);
    manageTenants.register(config.defaultTenant, config.defaultTenant);
    ports.manageTenants = manageTenants;
    ports.backup = new BackupUseCase(archive, ports.writeConfigChange);
    ports.transfer = new TransferUseCase(archive,
      [cast(IRecordFormat) new JsonRecordFormat(), new YamlRecordFormat(), new CsvRecordFormat()], ports.writeConfigChange);
    ports.health = new HealthUseCase(storage, auditLogVersion);
    ports.forCaller = (const Caller caller) @safe => guardPorts(ports, caller);
  }

  /// Creates the first login. Without one, nobody could use a new installation.
  void prepareLogins() {
    if (config.authMode != AuthMode.session)
      return;
    auto tenant = toId!TenantId(config.defaultTenant);
    if (ports.authenticate.hasUsers(tenant))
      return;
    if (config.adminPassword.length == 0) {
      if (tokenVerifier !is null)
        return; // logins come from the identity provider
      throw new AuditValidationException("There are no users yet: set AL_ADMIN_PASSWORD to create the first one"
          ~ " (AL_ADMIN_USER, default 'admin')");
    }
    ports.authenticate.ensureInitialAdmin(tenant, config.adminUser, config.adminPassword);
    logInfo("auditlog: created the first administrator '%s'", config.adminUser);
  }

  /// Tenants the retention worker looks after.
  TenantId[] retentionTenants() {
    return config.retentionTenants.length ? config.retentionTenants.map!(t => toId!TenantId(t)).array
      : ports.manageTenants.activeTenants;
  }
}
