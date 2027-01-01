/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Health of the service, without login:
///
///   GET /health        status of the service and its storage: 200 "UP", 503 "DOWN"
///   GET /health/live   the process answers: always 200 (restart it otherwise)
///   GET /health/ready  requests can be answered: 200, or 503 without storage and while stopping
///
/// The same below the REST root. Answers tell no details of errors; they are in the log.
module uim.platform.custom_domain.presentation.http.controllers.health;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class CustomDomainHealthController {
  protected ICheckHealth health;
  protected Json info;

  this(ICheckHealth health, const CustomDomainConfig config, string securityMode) {
    this.health = health;
    info = Json.emptyObject;
    info["service"] = config.serviceName;
    info["version"] = config.serviceVersion;
    info["mode"] = config.mode;
    info["storage"] = config.storage;
    info["security"] = securityMode;
  }

  void registerRoutes(URLRouter router, string restPath) {
    foreach (root; ["/health", "/" ~ restPath.strip("/") ~ "/health"]) {
      router.get(root, &all);
      router.get(root ~ "/live", &live);
      router.get(root ~ "/ready", &ready);
    }
    router.get("/api/v1/health", &all); // path of version 1
  }

  void all(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto j = info.clone;
    report(res, j);
  }

  void live(HTTPServerRequest req, HTTPServerResponse res) {
    send(res, 200, Json(["status": Json("UP")]));
  }

  void ready(HTTPServerRequest req, HTTPServerResponse res) {
    report(res, Json.emptyObject);
  }

  protected void report(HTTPServerResponse res, Json j) {
    auto r = health.check();
    j["status"] = r.ready ? "UP" : "DOWN";
    auto components = Json.emptyObject;
    foreach (c; r.components)
      components[c.name] = Json(["status": Json(c.up ? "UP" : "DOWN"), "kind": Json(c.kind)]);
    j["components"] = components;
    send(res, r.ready ? 200 : 503, j);
  }

  protected static void send(HTTPServerResponse res, int status, Json j) @trusted {
    res.headers["Cache-Control"] = "no-store";
    res.writeJsonBody(j, status);
  }
}
