/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// HTTP server entry point: REST /api/v1, OData v4, Fiori app.
module app;

import std.array : join;
import vibe.core.core : runApplication;
import vibe.core.log;
import vibe.http.router;
import vibe.http.server;
import neko.monitoring;

version (unittest) {
} else {
  int main() {
    auto config = loadConfig();
    configureLogging(config.logLevel);
    auto problems = config.problems;
    if (problems.length > 0) {
      foreach (p; problems)
        logError("configuration: %s", p);
      return 1;
    }

    auto container = new Container(config);
    auto uc = container.useCases;
    auto auth = new RequestAuthenticator(uc.authentication, config.authDisabled, config.defaultTenant);
    auto api = config.apiPath;

    auto router = new URLRouter;
    router.any("*", &(new SecurityHeaders(config.corsOrigins)).handle);

    // ── REST (driving adapters); specific routes before generic /:id routes ──
    new AuthController(uc.authentication, auth, api, config.xsuaa.enabled).registerRoutes(router);
    new UserController(uc.users, auth, api).registerRoutes(router);
    new SystemController(uc.dashboard, uc.retention, auth, api, config.toPublicJson).registerRoutes(router);
    new MetricController(uc.metrics, auth, api).registerRoutes(router);
    new CheckExecutionController(uc.checkExecution, auth, api).registerRoutes(router);
    new AlertController(uc.alerts, auth, api).registerRoutes(router);
    new ResourceController!MonitoredResource(uc.resources, auth, api ~ "/resources").registerRoutes(router);
    new ResourceController!MetricDefinition(uc.metricDefinitions, auth, api ~ "/metric-definitions").registerRoutes(router);
    new ResourceController!HealthCheck(uc.checks, auth, api ~ "/checks").registerRoutes(router);
    new ResourceController!AlertRule(uc.alertRules, auth, api ~ "/alert-rules").registerRoutes(router);
    new ResourceController!NotificationChannel(uc.channels, auth, api ~ "/channels").registerRoutes(router);

    // ── OData v4 (SAP Fiori) ──────────────────────────────────────────────
    new MonitoringODataService(auth, config.odataPath, uc.metrics, uc.checkExecution, uc.alerts, uc.resources,
        uc.metricDefinitions, uc.checks, uc.alertRules, uc.channels).registerRoutes(router);

    // ── Fiori app (local development) ─────────────────────────────────────
    auto frontend = new FrontendController(config.frontendDir);
    frontend.registerRoutes(router);

    container.startWorkers();

    auto settings = new HTTPServerSettings;
    settings.port = config.port;
    settings.bindAddresses = [config.host];
    settings.serverString = "neko-monitoring";
    settings.maxRequestSize = 16 * 1024 * 1024;
    if (config.accessLog)
      settings.accessLogToConsole = true;
    auto listener = listenHTTP(settings, router);
    scope (exit) {
      container.snapshots.flush();
      listener.stopListening();
    }

    logInfo("%s listening on %s:%d (storage=%s, auth=%s%s)", config.serviceName, config.host, config.port,
        config.storage, config.authMode, config.xsuaa.enabled ? "+xsuaa" : "");
    logInfo("  config from %s", config.sources.join(" → "));
    logInfo("  REST   %s/{auth,users,resources,metric-definitions,metrics,checks,check-results,alert-rules,alerts,channels,dashboard,health}", api);
    logInfo("  OData  %s ($metadata)", config.odataPath);
    if (frontend.available)
      logInfo("  Fiori  http://localhost:%d/index.html (%s)", config.port, config.frontendDir);
    if (config.probeIntervalSeconds > 0)
      logInfo("  active HTTP probes every %ds%s", config.probeIntervalSeconds,
          config.probeAllowedHosts.length > 0 ? " (allowed hosts: " ~ config.probeAllowedHosts.join(", ") ~ ")" : "");
    if (config.authDisabled)
      logWarn("authMode=none: authentication is DISABLED — never use this outside local development");
    if (container.ephemeralJwtSecret)
      logWarn("no jwtSecret configured: using a random key, tokens become invalid on restart (set MON_JWT_SECRET)");
    if (container.bootstrap.adminCreated) {
      if (container.bootstrap.generatedPassword.length > 0)
        logWarn("created initial user '%s' with generated password: %s  (change it after the first login)",
            container.bootstrap.adminUserName, container.bootstrap.generatedPassword);
      else
        logInfo("created initial user '%s' (password from configuration)", container.bootstrap.adminUserName);
    }

    return runApplication();
  }
}
