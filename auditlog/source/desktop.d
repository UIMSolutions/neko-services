/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entry point of configuration "desktop": the web pages in a native window, for the current user.
///
/// The HTTP server runs in a second thread on a free local port. It accepts only
/// the window, which knows a random token.
module desktop;

import core.sync.semaphore : Semaphore;
import core.thread : Thread;
import std.path : buildPath, expandTilde;
import std.process : environment;
import std.stdio : stderr;
import neko.services.auditlog;
import neko.services.auditlog.presentation.web;
import neko.services.auditlog.presentation.webview;
import vibe.http.router : URLRouter;

int main() {
  try {
    auto config = desktopConfig();
    auto token = new RandomTokenGenerator().newToken();
    auto downloads = downloadDirectory();
    auto started = new Semaphore();
    ushort port;
    string failure;

    auto backend = new Thread({
      try {
        auto container = new Container(config);
        scope (exit)
          container.storage.close();
        auto pages = new WebPages(container.ports, config, "desktop", token, downloads);
        HttpSetup setup;
        setup.ports = container.ports;
        setup.config = config;
        setup.localToken = token;
        setup.addPages = (URLRouter router) @safe { pages.registerRoutes(router); };
        auto server = new HttpServer(setup);
        port = server.port;
        started.notify();
        server.run();
      } catch (Exception e) {
        failure = e.msg;
        started.notify();
      }
    });
    backend.start();
    started.wait();
    if (failure.length)
      throw new Exception(failure);
    scope (exit) {
      requestStop();
      backend.join();
    }
    showWindow("Audit log", "http://127.0.0.1:" ~ port.to!string ~ "/desktop/start?token=" ~ token);
    return 0;
  } catch (Exception e) {
    stderr.writeln("neko-auditlog: ", e.msg);
    return 1;
  }
}

/// Local defaults: SQLite below the user's data directory, no login, a free port.
private AuditLogConfig desktopConfig() {
  auto config = loadConfig();
  config.authMode = AuthMode.local;
  config.host = "127.0.0.1";
  config.port = 0;
  config.tlsCert = config.tlsKey = "";
  config.secureCookies = false;
  config.sessionHours = 24 * 365; // the token dies with the program
  if ("AL_STORAGE" !in environment)
    config.storage = "sqlite";
  if ("AL_DATA_DIR" !in environment)
    config.dataDir = buildPath(environment.get("XDG_DATA_HOME", expandTilde("~/.local/share")), "neko-auditlog");
  config.validate();
  return config;
}
