/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.health;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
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

/// Health checks for load balancers and orchestrators. They need no login and reveal no details.
final class HealthEndpoints {
  private IHealthUseCase health;

  this(IHealthUseCase health) {
    this.health = health;
  }

  void registerRoutes(URLRouter router) {
    // The process answers. A database outage must not make Kubernetes restart it.
    router.get("/health/live", (HTTPServerRequest req, HTTPServerResponse res) @safe {
      res.writeBody(`{"status":"UP"}`, "application/json");
    });
    router.get("/health/ready", &report);
    router.get("/health", &report);
  }

  private void report(HTTPServerRequest req, HTTPServerResponse res) {
    auto r = health.check();
    res.statusCode = r.isReady ? 200 : 503;
    res.writeBody(healthJson(r).toString, "application/json");
  }
}

Json healthJson(const HealthReport r) {
  auto components = Json.emptyObject;
  foreach (c; r.components) {
    auto j = Json.emptyObject;
    j["status"] = c.status;
    j["kind"] = c.detail;
    components[c.name] = j;
  }
  auto j = Json.emptyObject;
  j["status"] = r.status;
  j["version"] = r.version_;
  j["uptimeSeconds"] = r.uptimeSeconds;
  j["components"] = components;
  return j;
}
