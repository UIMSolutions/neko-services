/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root: wires adapters, repositories and use cases.
module neko.monitoring.infrastructure.container;

import vibe.core.log;
import neko.monitoring.domain;
import neko.monitoring.application;
import neko.monitoring.ports;
import neko.monitoring.persistence;
import neko.monitoring.infrastructure.configuration;
import neko.monitoring.infrastructure.security;
import neko.monitoring.infrastructure.clients;
import neko.monitoring.infrastructure.workers;

@safe:

/// Driving ports handed to the presentation adapters.
struct UseCases {
  IAuthenticationUseCase authentication;
  IUserManagementUseCase users;
  IResourceUseCase!MonitoredResource resources;
  IResourceUseCase!MetricDefinition metricDefinitions;
  IResourceUseCase!HealthCheck checks;
  IResourceUseCase!AlertRule alertRules;
  IResourceUseCase!NotificationChannel channels;
  IMetricUseCase metrics;
  IHealthCheckUseCase checkExecution;
  IAlertUseCase alerts;
  IDashboardUseCase dashboard;
  IRetentionUseCase retention;
}

/// Optional replacements of driven adapters (tests).
struct Overrides {
  ISnapshotStorage storage;
  IHttpProber prober;
  INotifier notifier;
}

class Container {
  MonitoringConfig config;
  UseCases useCases;
  SnapshotWorker snapshots;
  RetentionWorker retentionWorker;
  EvaluationWorker evaluationWorker;
  ProbeWorker probeWorker;
  BootstrapResult bootstrap;
  /// true if the JWT secret was generated (tokens do not survive restarts)
  bool ephemeralJwtSecret;

  // repositories (kept for tests / diagnostics)
  MemoryMetricRepository metricRepo;
  MemoryHealthCheckResultRepository resultRepo;
  MemoryUserRepository userRepo;
  MemoryRefreshTokenRepository refreshTokens;

  this(MonitoringConfig config, Overrides overrides = Overrides.init) {
    this.config = config;
    auto secrets = new SecureSecretGenerator;
    auto hasher = new Pbkdf2PasswordHasher(config.passwordIterations);

    // ── driven adapters ──────────────────────────────────────────────────
    metricRepo = new MemoryMetricRepository(config.maxMetricPointsPerTenant);
    resultRepo = new MemoryHealthCheckResultRepository(config.maxResultsPerCheck);
    userRepo = new MemoryUserRepository;
    refreshTokens = new MemoryRefreshTokenRepository;
    auto resources = new MemoryTenantRepository!MonitoredResource(Collections.resources);
    auto definitions = new MemoryTenantRepository!MetricDefinition(Collections.metricDefinitions);
    auto checks = new MemoryTenantRepository!HealthCheck(Collections.healthChecks);
    auto rules = new MemoryTenantRepository!AlertRule(Collections.alertRules);
    auto alerts = new MemoryTenantRepository!Alert(Collections.alerts);
    auto channels = new MemoryTenantRepository!NotificationChannel(Collections.channels);

    ISnapshotStorage storage = overrides.storage;
    if (storage is null)
      storage = config.usesFileStorage
        ? cast(ISnapshotStorage) new JsonFileSnapshotStorage(config.dataDir)
        : new MemorySnapshotStorage;
    snapshots = new SnapshotWorker(storage, [
      cast(ISnapshotable) resources, definitions, metricRepo, checks, resultRepo, rules, alerts, channels,
      userRepo, refreshTokens
    ]);
    if (config.usesFileStorage || overrides.storage !is null)
      snapshots.restore();

    IHttpProber prober = overrides.prober !is null ? overrides.prober : new HttpProber;
    INotifier notifier = overrides.notifier !is null ? overrides.notifier : new HttpNotifier;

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
    auto alertService = new AlertService(alerts, rules, channels, metricRepo, notifier);
    useCases.alerts = alertService;
    useCases.authentication = new AuthenticationService(userRepo, refreshTokens, localTokens, external, hasher, secrets, auth);
    useCases.users = new UserManagementService(userRepo, refreshTokens, hasher);
    useCases.metrics = new MetricService(metricRepo, definitions, resources, alertService, config.maxBatchSize,
        config.metricRetentionDays);
    useCases.checkExecution = new HealthCheckService(checks, resultRepo, resources, alertService, prober,
        config.probeTimeoutSeconds, config.probeAllowedHosts);
    useCases.dashboard = new DashboardService(resources, checks, alerts, rules, definitions, metricRepo, channels, userRepo);
    useCases.retention = new RetentionService(metricRepo, resultRepo, alerts, refreshTokens,
        RetentionSettings(config.metricRetentionDays, config.checkResultRetentionDays, config.alertRetentionDays));

    void requireRef(R)(ITenantRepository!R repo, TenantId tenant, string id, string what) {
      R ignored;
      if (id.length > 0 && !repo.tryFind(tenant, id, ignored))
        throw new ValidationException("Unknown " ~ what ~ " '" ~ id ~ "'");
    }

    useCases.resources = new ResourceService!MonitoredResource(resources, "Monitored resource", Scope.write, null,
      (const ref MonitoredResource r) {
        // guard first, then cascade: checks (+ results), alerts and data points of the resource
        foreach (rule; rules.findAll(r.tenantId))
          if (rule.resourceId == r.id)
            throw new ConflictException("Alert rule '" ~ rule.name ~ "' still targets this resource");
        foreach (c; checks.findAll(r.tenantId))
          if (c.resourceId == r.id) {
            resultRepo.removeForCheck(r.tenantId, c.id);
            checks.remove(r.tenantId, c.id.value);
          }
        alerts.removeWhere(r.tenantId, (const ref Alert a) => a.resourceId == r.id);
        metricRepo.removeForResource(r.tenantId, r.id);
      });
    useCases.metricDefinitions = new ResourceService!MetricDefinition(definitions, "Metric definition", Scope.write,
      null, (const ref MetricDefinition d) {
        foreach (rule; rules.findAll(d.tenantId))
          if (rule.metricName == d.name)
            throw new ConflictException("Alert rule '" ~ rule.name ~ "' uses metric '" ~ d.name ~ "'");
      });
    useCases.checks = new ResourceService!HealthCheck(checks, "Health check", Scope.write, (const ref HealthCheck c) {
        requireRef(resources, c.tenantId, c.resourceId.value, "monitored resource");
        foreach (ch; c.channelIds)
          requireRef(channels, c.tenantId, ch.value, "notification channel");
      }, (const ref HealthCheck c) {
        resultRepo.removeForCheck(c.tenantId, c.id);
        alerts.removeWhere(c.tenantId, (const ref Alert a) => a.checkId == c.id && a.isActive);
      });
    useCases.alertRules = new ResourceService!AlertRule(rules, "Alert rule", Scope.write, (const ref AlertRule r) {
        requireRef(resources, r.tenantId, r.resourceId.value, "monitored resource");
        foreach (ch; r.channelIds)
          requireRef(channels, r.tenantId, ch.value, "notification channel");
      });
    useCases.channels = new ResourceService!NotificationChannel(channels, "Notification channel", Scope.write, null,
      (const ref NotificationChannel ch) {
        foreach (rule; rules.findAll(ch.tenantId))
          foreach (id; rule.channelIds)
            if (id == ch.id)
              throw new ConflictException("Alert rule '" ~ rule.name ~ "' still notifies this channel");
        foreach (c; checks.findAll(ch.tenantId))
          foreach (id; c.channelIds)
            if (id == ch.id)
              throw new ConflictException("Health check '" ~ c.name ~ "' still notifies this channel");
      });

    // ── first start ──────────────────────────────────────────────────────
    bootstrap = new BootstrapService(userRepo, definitions, hasher, secrets)
      .run(TenantId(config.defaultTenant), config.adminUser, config.adminPassword);
    if (bootstrap.adminCreated || bootstrap.definitionsCreated > 0)
      snapshots.flush();

    retentionWorker = new RetentionWorker(useCases.retention);
    evaluationWorker = new EvaluationWorker(useCases.alerts);
    probeWorker = new ProbeWorker(useCases.checkExecution);
  }

  void startWorkers() {
    snapshots.start(config.snapshotIntervalSeconds);
    retentionWorker.start(config.retentionIntervalMinutes);
    evaluationWorker.start(config.evaluationIntervalSeconds);
    probeWorker.start(config.probeIntervalSeconds);
  }
}
