/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.server;

import core.time : msecs, seconds;
import vibe.core.core : disableDefaultSignalHandlers, exitEventLoop, runEventLoop, runTask, setTimer, sleep;
import vibe.http.fileserver : HTTPFileServerSettings, serveStaticFiles;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPListener, HTTPServerRequest, HTTPServerResponse, HTTPServerSettings, HTTPServerErrorInfo, listenHTTP;
import vibe.stream.tls : createTLSContext, TLSContextKind;
import vibe.web.rest : registerRestInterface, RestInterfaceSettings;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.odata;
import neko.services.auditlog.presentation.rest;

@safe:

/// Everything the HTTP adapters need from outside.
struct HttpSetup {
  AuditLogPorts ports;
  IBearerVerifier verifier;
  AuditLogConfig config;
  string localToken; /// desktop only
  void delegate(URLRouter) @safe addPages; /// null for the headless service
}

/// The running HTTP server.
final class HttpServer {
  private HttpSetup setup;
  private HTTPListener listener;
  private size_t running; /// requests being served
  ushort port; /// the actual port, also if the configuration asked for 0

  this(HttpSetup setup) {
    this.setup = setup;
    auto config = setup.config;
    auto router = new URLRouter();
    auto health = new HealthEndpoints(setup.ports.health);
    health.registerRoutes(router);

    auto gate = new RequestGate(setup.ports.authenticate, setup.verifier, config, setup.localToken);
    router.any("*", &gate.enter);

    auto rest = new RestInterfaceSettings();
    rest.errorHandler = (req, res, error) @safe { writeRestError(req, res, error); };
    router.registerRestInterface!IAuditLogApi(new AuditLogApi(setup.ports), rest);
    new AuditLogODataController(setup.ports, config.odataPath).registerRoutes(router);
    if (setup.addPages !is null) {
      setup.addPages(router);
      auto files = new HTTPFileServerSettings();
      files.maxAge = 1.hours;
      router.get("*", serveStaticFiles(locatePublicDir(config), files)); // last: catches everything else
    }

    auto settings = new HTTPServerSettings();
    settings.port = config.port;
    settings.bindAddresses = [config.host];
    settings.maxRequestSize = config.maxUploadMb * 1024UL * 1024;
    settings.errorPageHandler = (HTTPServerRequest req, HTTPServerResponse res, HTTPServerErrorInfo error) @safe {
      auto j = Json.emptyObject;
      j["statusMessage"] = error.code < 500 ? error.message : "An internal error occurred";
      res.writeBody(j.toString, "application/json");
    };
    if (config.tlsCert.length) {
      settings.tlsContext = createTLSContext(TLSContextKind.server);
      settings.tlsContext.useCertificateChainFile(config.tlsCert);
      settings.tlsContext.usePrivateKeyFile(config.tlsKey);
    }
    listener = listenHTTP(settings, (HTTPServerRequest req, HTTPServerResponse res) @safe {
      running++;
      scope (exit)
        running--;
      router.handleRequest(req, res);
    });
    port = listener.bindAddresses[0].port;
    logInfo("%s %s on %s:%s, storage %s, login %s", config.serviceName, auditLogVersion, config.host, port,
      config.storage, config.authMode);
  }

  /// Serves until SIGTERM, SIGINT or stop().
  int run() {
    catchSignals();
    auto watch = setTimer(200.msecs, () @safe nothrow {
      if (signalled && !stopping)
        stop();
    }, true);
    scope (exit)
      watch.stop();
    return runEventLoop();
  }

  private bool stopping;

  /// Reports "not ready", waits for the load balancer, finishes open requests and ends the event loop.
  void stop() nothrow {
    stopping = true;
    runTask(() nothrow @safe {
      try {
        logInfo("auditlog: shutting down");
        setup.ports.health.beginShutdown();
        sleep(setup.config.shutdownDelaySeconds.seconds);
        listener.stopListening();
        foreach (_; 0 .. 200) { // at most 20 s, Kubernetes kills after 30
          if (running == 0)
            break;
          sleep(100.msecs);
        }
      } catch (Exception e)
        logError("auditlog: shutdown: %s", e.msg);
      exitEventLoop();
    });
  }
}

private shared bool signalled;

/// Ends a running server from another thread.
void requestStop() nothrow @nogc {
  import core.atomic : atomicStore;

  atomicStore(signalled, true);
}

private extern (C) void auditLogOnSignal(int) nothrow @nogc @system {
  import core.atomic : atomicStore;

  atomicStore(signalled, true);
}

private void catchSignals() @trusted {
  import core.stdc.signal : signal, SIGINT, SIGTERM;

  disableDefaultSignalHandlers();
  signal(SIGTERM, &auditLogOnSignal);
  signal(SIGINT, &auditLogOnSignal);
}
