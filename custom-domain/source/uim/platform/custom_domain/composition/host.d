/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The running service: all adapters that answer HTTP requests, from the start to the orderly end.
/// The programs server and service use it, and so can any other D program:
///
///   auto host = new CustomDomainHost(loadCustomDomainConfig(["port": Json(8101)]));
///   host.start();
///   scope (exit) host.stop();
///
/// Paths: /ui (web console), /api/v1/custom-domain (REST), /odata/v4/custom-domain, /auth, /health.
/// The mode "service" has no web console; the desktop has nothing but the console and /health.
module uim.platform.custom_domain.composition.host;

import core.time : msecs, seconds;
import std.stdio : File;
import vibe.core.core : runTask, sleep, yield;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPListener, HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, HTTPServerSettings, listenHTTP;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import uim.platform.custom_domain.application;
import uim.platform.custom_domain.composition;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Is the web console part of this program?
version (CustomDomainHeadless)
  enum bool hasConsole = false;
else
  enum bool hasConsole = true;

/// Keeps other processes away from the data file.
File lockStorage(const CustomDomainConfig config) {
  return config.storage == "file" ? lockDataFile(config.dataFile) : File.init;
}

class CustomDomainHost {
  CustomDomainContainer container;
  protected CustomDomainConfig config;
  protected File lock;
  protected HTTPListener[] listeners; /// the first one is that of port
  protected bool listening;
  protected size_t active; /// requests without an answer yet

  this(CustomDomainConfig config) @trusted {
    enforce(hasConsole || config.isHeadless, configEnvPrefix ~ "_MODE: this program has no web console");
    this.config = config;
    lock = lockStorage(config); // before the store reads the file
    container = new CustomDomainContainer(config);
  }

  /// Listen for requests. They are answered when the event loop runs.
  void start() @trusted {
    auto security = container.security;
    container.engine.enforceScopes = security.requireAuthentication;
    prepare();

    enum formOverhead = 64 * 1024; // the other parts of a multipart form
    auto uploads = [config.restPath ~ "/import", config.restPath ~ "/restore"];
    static if (hasConsole)
      uploads ~= [consolePath ~ "/data/import", consolePath ~ "/data/restore"];
    HTTPServerSettings settingsOf(ushort port, bool tls) {
      auto settings = new HTTPServerSettings;
      settings.port = port;
      settings.bindAddresses = [config.host];
      settings.maxRequestSize = config.maxUploadBytes + formOverhead;
      if (tls) {
        settings.tlsContext = createTLSContext(TLSContextKind.server);
        settings.tlsContext.useCertificateChainFile(config.tlsCertFile);
        settings.tlsContext.usePrivateKeyFile(config.tlsKeyFile);
      }
      return settings;
    }

    HTTPServerSettings[] wanted;
    if (config.httpEnabled)
      wanted ~= settingsOf(config.port, false);
    if (config.httpsEnabled)
      wanted ~= settingsOf(config.httpEnabled ? config.httpsPort : config.port, true);
    auto router = routes();
    auto guarded = withBodyLimit(withAccessGuard(&router.handleRequest, security, container.ports),
      (string path) => uploads.canFind(path) ? config.maxUploadBytes + formOverhead : config.maxRequestBytes);
    auto handler = counted(withRequestLogging(withLanguage(guarded, config.defaultLanguage), config.serviceName));
    scope (failure) { // for example the second port is in use
      foreach (l; listeners)
        l.stopListening();
      listeners = null;
    }
    foreach (settings; wanted)
      listeners ~= listenHTTP(settings, handler);
    listening = true;
    new LogRetentionWorker(container.ports.auditLog, &container.workerTenants).start();
    logServiceEvent("info", "listening", Json([
        "mode": Json(config.mode), "scheme": Json(config.scheme), "host": Json(config.host), "port": Json(port),
        "httpsPort": config.httpsEnabled ? Json(httpsPort) : Json(null),
        "storage": Json(config.storage), "security": Json(security.mode), "console": Json(withConsole ? consoleRoot : ""),
        "rest": Json(config.isDesktop ? "" : config.restPath), "odata": Json(config.isDesktop ? "" : config.odataPath)
      ]));
  }

  /// The port in use; it differs from the configured one if that is 0.
  ushort port() const @trusted {
    return (cast() listeners[0]).bindAddresses[0].port;
  }

  /// The port of HTTPS: that of port if HTTP is off; 0 if HTTPS is off.
  ushort httpsPort() const @trusted {
    return config.httpsEnabled ? (cast() listeners[$ - 1]).bindAddresses[0].port : 0;
  }

  /// End in an orderly way: report "not ready", take no new connections, finish the running requests.
  void stop() {
    if (!listening)
      return;
    listening = false;
    container.ports.health.drain();
    if (config.shutdownDelaySeconds > 0)
      sleep(config.shutdownDelaySeconds.seconds);
    foreach (l; listeners)
      l.stopListening();
    auto end = MonoTime.currTime + config.shutdownGraceSeconds.seconds;
    while (active > 0 && MonoTime.currTime < end)
      sleep(20.msecs);
    logServiceEvent(active ? "warn" : "info", "stopped", Json(["unfinishedRequests": Json(active)]));
  }

  protected bool withConsole() const {
    return hasConsole && !config.isHeadless;
  }

  static if (hasConsole)
    protected enum consoleRoot = consolePath;
  else
    protected enum consoleRoot = "";

  /// Every route of the configured mode.
  protected URLRouter routes() {
    auto security = container.security;
    auto router = new URLRouter;
    new CustomDomainHealthController(container.ports.health, config, security.mode).registerRoutes(router, config.restPath);
    static if (hasConsole)
      if (withConsole) {
        new WebDataController(container.engine, container.ports, config, security).registerRoutes(router);
        router.get("/", (HTTPServerRequest req, HTTPServerResponse res) { res.redirect(consolePath); });
      }
    if (!config.isDesktop) {
      new AuthController(container.ports, security, config.defaultLanguage).registerRoutes(router);
      new CustomDomainRestController(container.engine, container.ports, security, config.restPath, config.maxRequestBytes,
        config.maxUploadBytes).registerRoutes(router);

      auto odata = new ODataController(container.engine, config.odataPath, config.defaultTenant);
      odata.verifier = security.verifier;
      odata.requireAuthentication = security.requireAuthentication;
      odata.maxBodySize = config.maxRequestBytes;
      odata.registerRoutes(router);
    }
    router.any("*", (HTTPServerRequest req, HTTPServerResponse res) { writeErrorBody(res, 404, "NotFound", "Not found"); });
    return router;
  }

  protected HTTPServerRequestDelegate counted(HTTPServerRequestDelegate handler) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
      active++;
      scope (exit)
        active--;
      handler(req, res);
    };
  }

  /// Built-in roles and the first administrator (built-in login).
  protected void prepare() {
    if (config.storage == "memory")
      logServiceEvent("warn", "the storage is the memory: all data ends with this process", Json([
          "hint": Json("set CUSTOM_DOMAIN_STORAGE to file, sqlite, postgres or mongodb")
        ]));
    if (container.security.generatedSecret)
      logServiceEvent("warn", "no jwtSecret configured: using a random secret, sessions end with this process",
        Json(["hint": Json("set CUSTOM_DOMAIN_JWT_SECRET (at least 32 characters)")]));
    auto password = container.bootstrap();
    if (password.length)
      logServiceEvent("warn", "created the first administrator with a generated password", Json([
          "tenant": Json(config.defaultTenant), "user": Json(config.adminUser), "password": Json(password),
          "hint": Json("change it after the first login")
        ]));
  }
}

/// Runs until SIGTERM or SIGINT. Returns the exit code of the process.
int runHost(CustomDomainConfig config) @trusted {
  import core.stdc.signal : signal, SIGINT, SIGTERM;
  import core.sys.posix.signal : SIG_IGN, SIGPIPE;
  import eventcore.core : eventDriver;
  import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop;

  disableDefaultSignalHandlers(); // they end the loop at once, in the middle of answers
  signal(SIGPIPE, SIG_IGN);
  auto host = new CustomDomainHost(config);
  host.start();
  bool stopping;
  typeof(eventDriver.signals.listen(0, null))[] listeners;
  foreach (number; [SIGTERM, SIGINT])
    listeners ~= eventDriver.signals.listen(number, (id, status, n) @safe nothrow {
      if (stopping) // asked twice: now
        return exitEventLoop();
      stopping = true;
      runTask(() nothrow @safe {
        try
          host.stop();
        catch (Exception) { // ends anyway
        }
        exitEventLoop();
      });
    });
  scope (exit)
    foreach (l; listeners)
      eventDriver.signals.releaseRef(l);
  return runEventLoop();
}
