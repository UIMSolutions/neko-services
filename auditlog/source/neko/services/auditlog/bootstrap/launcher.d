/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.bootstrap.launcher;

import std.stdio : stderr;
import vibe.http.router : URLRouter;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;
import neko.services.auditlog.persistence;
import neko.services.auditlog.infrastructure;
import neko.services.auditlog.presentation;
import neko.services.auditlog.bootstrap.container;

@safe:

/// Adds the web pages; the headless service passes null.
alias PagesFactory = void delegate(URLRouter) @safe delegate(AuditLogPorts, AuditLogConfig) @safe;

/// Starts the HTTP application and serves until it is told to stop. Returns the exit code.
int serve(PagesFactory pages) {
  try {
    auto config = loadConfig();
    configureLogging(config.logLevel);
    auto container = new Container(config);
    scope (exit)
      container.storage.close();
    container.prepareLogins();

    HttpSetup setup;
    setup.ports = container.ports;
    setup.verifier = container.tokenVerifier;
    setup.config = config;
    if (pages !is null)
      setup.addPages = pages(container.ports, config);
    auto server = new HttpServer(setup);

    auto worker = new RetentionWorker(container.ports.enforceRetention, &container.retentionTenants);
    worker.start(config.retentionIntervalMinutes);
    scope (exit)
      worker.stop();
    return server.run();
  } catch (Exception e) {
    () @trusted { stderr.writeln("neko-auditlog: ", e.msg); }();
    return 1;
  }
}
