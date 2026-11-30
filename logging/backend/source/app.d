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
import neko.services.logging;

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

    // ── REST (driving adapters) ───────────────────────────────────────────
    new AuthController(uc.authentication, auth, api, config.xsuaa.enabled).registerRoutes(router);
    new UserController(uc.users, auth, api).registerRoutes(router);
    new LogController(uc.ingestion, uc.search, auth, api).registerRoutes(router);
    new TraceController(uc.traces, auth, api).registerRoutes(router);
    new AlertController(uc.alerts, auth, api).registerRoutes(router);
    new ResourceController!LogStream(uc.streams, auth, api ~ "/streams").registerRoutes(router);
    new ResourceController!Dashboard(uc.dashboards, auth, api ~ "/dashboards").registerRoutes(router);
    new ResourceController!RetentionPolicy(uc.retentionPolicies, auth, api ~ "/retention").registerRoutes(router);
    new ResourceController!AlertRule(uc.alertRules, auth, api ~ "/alert-rules").registerRoutes(router);
    new ResourceController!NotificationChannel(uc.channels, auth, api ~ "/channels").registerRoutes(router);
    new ResourceController!Pipeline(uc.pipelines, auth, api ~ "/pipelines").registerRoutes(router);
    new SystemController(uc.overview, uc.retention, auth, api, config.toPublicJson).registerRoutes(router);

    // ── OData v4 (SAP Fiori) ──────────────────────────────────────────────
    new LoggingODataService(auth, config.odataPath, uc.search, uc.traces, uc.alerts, uc.alertRules,
        uc.streams, uc.pipelines, uc.dashboards, uc.channels, uc.retentionPolicies).registerRoutes(router);

    // ── Fiori app (local development) ─────────────────────────────────────
    auto frontend = new FrontendController(config.frontendDir);
    frontend.registerRoutes(router);

    container.startWorkers();

    auto settings = new HTTPServerSettings;
    settings.port = config.port;
    settings.bindAddresses = [config.host];
    settings.serverString = "neko-logging";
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
    logInfo("  REST   %s/{auth,users,logs,traces,alerts,streams,dashboards,retention,alert-rules,channels,pipelines,overview,health}", api);
    logInfo("  OData  %s ($metadata)", config.odataPath);
    if (frontend.available)
      logInfo("  Fiori  http://localhost:%d/index.html (%s)", config.port, config.frontendDir);
    if (config.authDisabled)
      logWarn("authMode=none: authentication is DISABLED — never use this outside local development");
    if (container.ephemeralJwtSecret)
      logWarn("no jwtSecret configured: using a random key, tokens become invalid on restart (set LOG_JWT_SECRET)");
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
