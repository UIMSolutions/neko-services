/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Serves the Fiori app (frontend/) for local development. On Cloud Foundry
/// the approuter serves it instead (DMS_FRONTEND_DIR="").
module neko.services.documents.presentation.web;

import std.file : exists, isDir;
import std.path : buildPath;
import vibe.http.fileserver;
import vibe.http.router;
import vibe.http.server;

@safe:

class FrontendController {
  private string directory;

  this(string directory) {
    this.directory = directory;
  }

  bool available() const @trusted {
    return directory.length > 0 && directory.exists && directory.isDir && buildPath(directory, "index.html").exists;
  }

  void registerRoutes(URLRouter router) {
    if (!available)
      return;
    auto settings = new HTTPFileServerSettings;
    settings.maxAge = 0.seconds;
    router.get("/", (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/index.html"); });
    router.get("*", serveStaticFiles(directory, settings));
  }
}

private auto seconds(int n) {
  import core.time : dur;

  return dur!"seconds"(n);
}
