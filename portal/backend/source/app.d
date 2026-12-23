/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Composition root: configuration → container → driving adapters → HTTP(S) server.
module app;

import std.array : join;
import vibe.core.core : runApplication;
import vibe.core.log;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.session : MemorySessionStore;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import uim.platform.portal;

version (unittest) {
}
else {
  void main() {
    auto config = loadConfig();
    configureLogging(config.logLevel);
    auto c = buildContainer(config);

    // First start: default roles and an administrator
    auto adminPassword = config.adminPassword;
    bool generated;
    if (adminPassword.length == 0 && c.repos.users.count == 0) {
      adminPassword = randomToken(12);
      generated = true;
    }
    auto boot = bootstrapPortal(c.repos, c.hasher, config.adminUser, adminPassword);
    if (boot.rolesCreated)
      logInfo("Created the roles Administrator, Editor and Viewer");
    if (boot.adminCreated)
      logWarn("Created administrator '%s'%s", config.adminUser,
        generated ? " with password " ~ adminPassword ~ " (change it under My profile)" : "");

    auto router = new URLRouter;
    auto files = new HTTPFileServerSettings;
    files.serverPathPrefix = "/static";
    router.get("/static/*", serveStaticFiles("public/", files));

    new HealthController(c).registerRoutes(router);
    new RestController(c).registerRoutes(router);
    auto web = new WebController(c);
    web.registerRoutes(router);

    auto settings = new HTTPServerSettings;
    settings.port = config.port;
    settings.bindAddresses = [config.host];
    settings.sessionStore = new MemorySessionStore;
    settings.sessionIdCookie = "portal_session";
    settings.sessionOptions = config.tls ? SessionOption.httpOnly | SessionOption.secure : SessionOption.httpOnly;
    settings.maxRequestSize = config.maxUploadBytes + 1024 * 1024;
    settings.errorPageHandler = &web.errorPage;
    if (config.tls) {
      settings.tlsContext = createTLSContext(TLSContextKind.server);
      settings.tlsContext.useCertificateChainFile(config.tlsCertFile);
      settings.tlsContext.usePrivateKeyFile(config.tlsKeyFile);
    }

    auto listener = listenHTTP(settings, (HTTPServerRequest req, HTTPServerResponse res) @safe {
      setSecurityHeaders(res, config.tls);
      scope (exit)
        c.metrics.record(res.statusCode);
      router.handleRequest(req, res);
    });
    scope (exit)
      listener.stopListening();

    logInfo("%s listening on %s://%s:%d (storage=%s, config: %s)", config.serviceName,
      config.tls ? "https" : "http", config.host, config.port, config.storage, config.sources.join(" → "));
    logInfo("  Web   /           (English, Deutsch)");
    logInfo("  REST  /api/v1     (Bearer token from POST /api/v1/auth/token)");
    logInfo("  Health /health");
    runApplication();
  }
}
