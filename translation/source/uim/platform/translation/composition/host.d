/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The running service: all adapters that answer HTTP requests, from the start to the orderly end.
/// The programs server and service use it, and so can any other D program:
///
///   auto host = new TranslationHost(loadTranslationConfig(["port": Json(8096)]));
///   host.start();
///   scope (exit) host.stop();
///
/// Paths: /ui (web console), /api/v1/translation (REST), /odata/v4/translation, /auth, /health, and those of the
/// SAP Translation Hub: /translationhub/api/v2 and /document-translation/api/v1.
/// The mode "service" has no web console; the desktop has nothing but the console and /health.
module uim.platform.translation.composition.host;

import core.time : msecs, seconds;
import std.stdio : File;
import vibe.core.core : runTask, sleep, yield;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPListener, HTTPServerRequest, HTTPServerRequestDelegate, HTTPServerResponse, HTTPServerSettings, listenHTTP;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import uim.platform.translation.application;
import uim.platform.translation.composition;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Is the web console part of this program?
version (TranslationHeadless)
  enum bool hasConsole = false;
else
  enum bool hasConsole = true;

/// Keeps other processes away from the data file.
File lockStorage(const TranslationConfig config) {
  return config.storage == "file" ? lockDataFile(config.dataFile) : File.init;
}

class TranslationHost {
  TranslationContainer container;
  protected TranslationConfig config;
  protected File lock;
  protected HTTPListener[] listeners; /// HTTP, then HTTPS, as far as they are on
  protected bool listening;
  protected JobWorker worker;
  protected size_t active; /// requests without an answer yet

  this(TranslationConfig config) @trusted {
    enforce(hasConsole || config.isHeadless, configEnvPrefix ~ "_MODE: this program has no web console");
    this.config = config;
    lock = lockStorage(config); // before the store reads the file
    container = new TranslationContainer(config);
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
    auto router = routes();
    auto guarded = withBodyLimit(withAccessGuard(&router.handleRequest, security, container.ports),
      (string path) => uploads.canFind(path) || isUploadPath(path, config.restPath) ? config.maxUploadBytes + formOverhead : config.maxRequestBytes);
    auto handler = counted(withRequestLogging(withLanguage(guarded, config.defaultLanguage), config.serviceName));

    HTTPListener listen(ushort port, bool tls) {
      auto settings = new HTTPServerSettings;
      settings.port = port;
      settings.bindAddresses = [config.host];
      settings.maxRequestSize = config.maxUploadBytes + formOverhead;
      if (tls) {
        settings.tlsContext = createTLSContext(TLSContextKind.server);
        settings.tlsContext.useCertificateChainFile(config.tlsCertFile);
        settings.tlsContext.usePrivateKeyFile(config.tlsKeyFile);
      }
      return listenHTTP(settings, handler);
    }

    scope (failure) // not only one of the two
      closeListeners();
    if (config.httpEnabled)
      listeners ~= listen(config.port, false);
    if (config.httpsEnabled)
      listeners ~= listen(config.httpsPort, true);
    listening = true;
    worker = new JobWorker(container.ports.jobs, &container.workerTenants);
    if (config.jobIntervalSeconds > 0)
      worker.start(config.jobIntervalSeconds);
    new LogRetentionWorker(container.ports.auditLog, &container.workerTenants).start();
    logServiceEvent("info", "listening", Json([
        "mode": Json(config.mode), "host": Json(config.host), "http": config.httpEnabled ? Json(httpPort) : Json(false),
        "https": config.httpsEnabled ? Json(httpsPort) : Json(false),
        "storage": Json(config.storage), "security": Json(security.mode), "console": Json(withConsole ? consoleRoot : ""),
        "rest": Json(config.isDesktop ? "" : config.restPath), "odata": Json(config.isDesktop ? "" : config.odataPath)
      ]));
  }

  /// The port in use, of HTTP if it is on; it differs from the configured one if that is 0.
  ushort port() const {
    return portOf(0);
  }

  /// 0 = HTTP is off.
  ushort httpPort() const {
    return config.httpEnabled ? portOf(0) : 0;
  }

  /// 0 = HTTPS is off.
  ushort httpsPort() const {
    return config.httpsEnabled ? portOf(listeners.length - 1) : 0;
  }

  private ushort portOf(size_t index) const @trusted {
    return (cast() listeners[index]).bindAddresses[0].port;
  }

  private void closeListeners() {
    foreach (l; listeners)
      l.stopListening();
    listeners = null;
  }

  /// End in an orderly way: report "not ready", take no new connections, finish the running requests.
  void stop() {
    if (!listening)
      return;
    listening = false;
    container.ports.health.drain();
    if (config.shutdownDelaySeconds > 0)
      sleep(config.shutdownDelaySeconds.seconds);
    worker.stop();
    closeListeners();
    auto end = MonoTime.currTime + config.shutdownGraceSeconds.seconds;
    while ((active > 0 || worker.isRunning) && MonoTime.currTime < end)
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
    new TranslationHealthController(container.ports.health, config, security.mode).registerRoutes(router, config.restPath);
    static if (hasConsole)
      if (withConsole) {
        new WebDataController(container.engine, container.ports, config, security).registerRoutes(router);
        router.get("/", (HTTPServerRequest req, HTTPServerResponse res) { res.redirect(consolePath); });
      }
    if (!config.isDesktop) {
      new AuthController(container.ports, security, config.defaultLanguage).registerRoutes(router);
      new TranslationRestController(container.engine, container.ports, security, config.restPath, config.maxRequestBytes,
        config.maxUploadBytes).registerRoutes(router);

      new SoftwareTranslationController(ports: container.ports, security: security, maxBody: config.maxRequestBytes).registerRoutes(router);
      new DocumentTranslationController(ports: container.ports, security: security, maxBody: config.maxUploadBytes).registerRoutes(router);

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
          "hint": Json("set TRANSLATION_STORAGE to file, sqlite, postgres or mongodb")
        ]));
    if (container.security.generatedSecret)
      logServiceEvent("warn", "no jwtSecret configured: using a random secret, sessions end with this process",
        Json(["hint": Json("set TRANSLATION_JWT_SECRET (at least 32 characters)")]));
    auto password = container.bootstrap();
    if (password.length)
      logServiceEvent("warn", "created the first administrator with a generated password", Json([
          "tenant": Json(config.defaultTenant), "user": Json(config.adminUser), "password": Json(password),
          "hint": Json("change it after the first login")
        ]));
  }
}

/// Runs until SIGTERM or SIGINT. Returns the exit code of the process.
int runHost(TranslationConfig config) @trusted {
  import core.stdc.signal : signal, SIGINT, SIGTERM;
  import core.sys.posix.signal : SIG_IGN, SIGPIPE;
  import eventcore.core : eventDriver;
  import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop;

  disableDefaultSignalHandlers(); // they end the loop at once, in the middle of answers
  signal(SIGPIPE, SIG_IGN);
  auto host = new TranslationHost(config);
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
