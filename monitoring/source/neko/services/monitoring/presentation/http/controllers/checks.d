/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Health check execution (CRUD of checks: ResourceController at {api}/checks).
///
///   POST {api}/checks/:id/results     agent reports a result         (scope Ingest)
///   GET  {api}/checks/:id/results?top recent results, newest first    (scope Read)
///   POST {api}/checks/:id/run         probe now (availability/customHttp) (scope Write)
///   GET  {api}/check-results?top      newest results of all checks    (scope Read)
module neko.monitoring.presentation.http.controllers.checks;

import vibe.http.router;
import vibe.http.server;
import neko.monitoring.application.dtos;
import neko.monitoring.ports.usecases;
import neko.monitoring.presentation.http.support;
import neko.monitoring.presentation.http.security;

@safe:

class CheckExecutionController {
  private IHealthCheckUseCase checks;
  private RequestAuthenticator auth;
  private string api;

  this(IHealthCheckUseCase checks, RequestAuthenticator auth, string apiPath) {
    this.checks = checks;
    this.auth = auth;
    this.api = apiPath;
  }

  void registerRoutes(URLRouter router) {
    router.post(api ~ "/checks/:id/results", &record);
    router.get(api ~ "/checks/:id/results", &results);
    router.post(api ~ "/checks/:id/run", &run);
    router.get(api ~ "/check-results", &recent);
  }

  void record(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, checks.record(principal, req.params["id"], readBody!RecordResultRequest(req)), 201);
    });
  }

  void results(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendList(res, checks.results(principal, req.params["id"], cast(size_t) queryLong(req, "top", 100)));
    });
  }

  void run(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, checks.runNow(auth.require(req), req.params["id"])); });
  }

  void recent(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendList(res, checks.recentResults(principal, cast(size_t) queryLong(req, "top", 100)));
    });
  }
}
