/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root: wires adapters, repositories and use cases.
module neko.services.logging.infrastructure.container;

import vibe.core.log;
import neko.services.logging.domain;
import neko.services.logging.application;
import neko.services.logging.ports;
import neko.services.logging.persistence;
import neko.services.logging.infrastructure.configuration;
import neko.services.logging.infrastructure.security;
import neko.services.logging.infrastructure.clients;
import neko.services.logging.infrastructure.workers;

@safe:

/// Driving ports handed to the presentation adapters.
struct UseCases {
  IAuthenticationUseCase authentication;
  IUserManagementUseCase users;
  ILogIngestionUseCase ingestion;
  ILogSearchUseCase search;
  ITraceUseCase traces;
  IAlertUseCase alerts;
  IOverviewUseCase overview;
  IRetentionUseCase retention;
  IResourceUseCase!LogStream streams;
  IResourceUseCase!Dashboard dashboards;
  IResourceUseCase!RetentionPolicy retentionPolicies;
  IResourceUseCase!AlertRule alertRules;
  IResourceUseCase!NotificationChannel channels;
  IResourceUseCase!Pipeline pipelines;
}

class Container {
  LoggingConfig config;
  UseCases useCases;
  SnapshotWorker snapshots;
  RetentionWorker retentionWorker;
  BootstrapResult bootstrap;
  /// true if the JWT secret was generated (tokens do not survive restarts)
  bool ephemeralJwtSecret;

  // repositories (kept for tests / diagnostics)
  MemoryLogEntryRepository logs;
  MemorySpanRepository spans;
  MemoryUserRepository userRepo;
  MemoryRefreshTokenRepository refreshTokens;

  this(LoggingConfig config, ISnapshotStorage storageOverride = null) {
    this.config = config;
    auto secrets = new SecureSecretGenerator;
    auto hasher = new Pbkdf2PasswordHasher(config.passwordIterations);

    // ── driven adapters ──────────────────────────────────────────────────
    logs = new MemoryLogEntryRepository(config.maxEntriesPerTenant);
    spans = new MemorySpanRepository;
    userRepo = new MemoryUserRepository;
    refreshTokens = new MemoryRefreshTokenRepository;
    auto streams = new MemoryTenantRepository!LogStream(Collections.logStreams);
    auto dashboards = new MemoryTenantRepository!Dashboard(Collections.dashboards);
    auto policies = new MemoryTenantRepository!RetentionPolicy(Collections.retentionPolicies);
    auto rules = new MemoryTenantRepository!AlertRule(Collections.alertRules);
    auto alerts = new MemoryTenantRepository!Alert(Collections.alerts);
    auto channels = new MemoryTenantRepository!NotificationChannel(Collections.channels);
    auto pipelines = new MemoryTenantRepository!Pipeline(Collections.pipelines);

    ISnapshotStorage storage = storageOverride;
    if (storage is null)
      storage = config.usesFileStorage
        ? cast(ISnapshotStorage) new JsonFileSnapshotStorage(config.dataDir)
        : new MemorySnapshotStorage;
    snapshots = new SnapshotWorker(storage, [
      cast(ISnapshotable) logs, spans, userRepo, refreshTokens, streams, dashboards, policies, rules,
      alerts, channels, pipelines
    ]);
    if (config.usesFileStorage || storageOverride !is null)
      snapshots.restore();

    // ── security ─────────────────────────────────────────────────────────
    auto secret = config.jwtSecret;
    if (secret.length == 0) {
      secret = secrets.randomToken(48);
      ephemeralJwtSecret = true;
    }
    auto localTokens = new Hs256TokenService(secret, config.jwtIssuer, config.jwtAudience);
    ITokenService[] external;
    if (config.xsuaa.enabled && config.xsuaa.verificationKey.length > 0)
      external ~= new XsuaaTokenVerifier(config.xsuaa.verificationKey, config.xsuaa.xsappname, config.xsuaa.clientId);

    AuthSettings auth;
    auth.issuer = config.jwtIssuer;
    auth.audience = config.jwtAudience;
    auth.defaultTenant = config.defaultTenant;
    auth.accessTokenTtlSeconds = config.accessTokenTtlSeconds;
    auth.refreshTokenTtlSeconds = config.refreshTokenTtlSeconds;

    // ── use cases ────────────────────────────────────────────────────────
    auto alertService = new AlertService(alerts, rules, channels, logs, new HttpNotifier);
    useCases.authentication = new AuthenticationService(userRepo, refreshTokens, localTokens, external, hasher, secrets, auth);
    useCases.users = new UserManagementService(userRepo, refreshTokens, hasher);
    useCases.ingestion = new LogIngestionService(logs, pipelines, streams, alertService, config.maxBatchSize);
    useCases.search = new LogSearchService(logs);
    useCases.traces = new TraceService(spans, config.maxBatchSize);
    useCases.alerts = alertService;
    useCases.overview = new OverviewService(logs, spans, streams, dashboards, rules, alerts, pipelines, channels, userRepo);
    useCases.retention = new RetentionService(logs, spans, alerts, policies, refreshTokens, config.defaultRetentionDays);

    void requireRef(R)(ITenantRepository!R repo, TenantId tenant, string id, string what) {
      R ignored;
      if (id.length > 0 && !repo.tryFind(tenant, id, ignored))
        throw new ValidationException("Unknown " ~ what ~ " '" ~ id ~ "'");
    }

    useCases.streams = new ResourceService!LogStream(streams, "Log stream", Scope.write,
        (const ref LogStream s) => requireRef(policies, s.tenantId, s.retentionPolicyId.value, "retention policy"));
    useCases.dashboards = new ResourceService!Dashboard(dashboards, "Dashboard");
    useCases.retentionPolicies = new ResourceService!RetentionPolicy(policies, "Retention policy", Scope.admin);
    useCases.alertRules = new ResourceService!AlertRule(rules, "Alert rule", Scope.write, (const ref AlertRule r) {
      foreach (c; r.channelIds)
        requireRef(channels, r.tenantId, c.value, "notification channel");
      requireRef(streams, r.tenantId, r.streamId.value, "log stream");
    });
    useCases.channels = new ResourceService!NotificationChannel(channels, "Notification channel");
    useCases.pipelines = new ResourceService!Pipeline(pipelines, "Pipeline", Scope.write,
        (const ref Pipeline p) => requireRef(streams, p.tenantId, p.targetStreamId.value, "log stream"));

    // ── first start ──────────────────────────────────────────────────────
    bootstrap = new BootstrapService(userRepo, streams, policies, hasher, secrets)
      .run(TenantId(config.defaultTenant), config.adminUser, config.adminPassword, config.defaultRetentionDays);
    if (bootstrap.adminCreated)
      snapshots.flush();

    retentionWorker = new RetentionWorker(useCases.retention);
  }

  void startWorkers() {
    snapshots.start(config.snapshotIntervalSeconds);
    retentionWorker.start(config.retentionIntervalMinutes);
  }
}
