/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Dashboard, health, value helps and administrative operations.
///
///   GET  {api}/health                  public liveness / readiness
///   GET  {api}/dashboard               KPIs + resource health (scope Read; alias /overview)
///   GET  {api}/resources/:id/overview  resource object page    (scope Read)
///   GET  {api}/meta/enums              allowed values of all enumerations (public)
///   POST {api}/admin/retention         run retention for the caller's tenant now (scope Admin)
module neko.monitoring.presentation.http.controllers.system;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.monitoring.domain;
import neko.monitoring.ports.usecases;
import neko.monitoring.presentation.http.support;
import neko.monitoring.presentation.http.security;

@safe:

class SystemController {
  private IDashboardUseCase dashboard;
  private IRetentionUseCase retention;
  private RequestAuthenticator auth;
  private string api;
  private Json info;
  private long startedAt;

  this(IDashboardUseCase dashboard, IRetentionUseCase retention, RequestAuthenticator auth, string apiPath, Json info) {
    this.dashboard = dashboard;
    this.retention = retention;
    this.auth = auth;
    this.api = apiPath;
    this.info = info;
    this.startedAt = nowMillis();
  }

  /// Must be registered before the generic /resources/:id routes.
  void registerRoutes(URLRouter router) {
    router.get(api ~ "/health", &health);
    router.get(api ~ "/dashboard", &summary);
    router.get(api ~ "/overview", &summary);
    router.get(api ~ "/resources/:id/overview", &resourceOverview);
    router.get(api ~ "/meta/enums", &enums);
    router.post(api ~ "/admin/retention", &runRetention);
  }

  void health(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    j["status"] = "UP";
    j["service"] = info["serviceName"];
    j["uptimeSeconds"] = (nowMillis() - startedAt) / 1000;
    res.writeJsonBody(j, 200);
  }

  void summary(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, dashboard.summary(auth.require(req))); });
  }

  void resourceOverview(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, dashboard.resourceOverview(auth.require(req), req.params["id"])); });
  }

  void runRetention(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      principal.require(Scope.admin);
      sendJson(res, retention.enforce(principal.tenantId));
    });
  }

  void enums(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    void add(E)(string name) {
      j[name] = serializeToJson(memberValues!E);
    }

    add!ResourceType("resourceType");
    add!ResourceState("resourceState");
    add!MetricCategory("metricCategory");
    add!MetricUnit("metricUnit");
    add!AggregationMethod("aggregationMethod");
    add!CheckType("checkType");
    add!CheckStatus("checkStatus");
    add!ThresholdOperator("thresholdOperator");
    add!AlertSeverity("alertSeverity");
    add!AlertState("alertState");
    add!AlertSource("alertSource");
    add!ChannelType("channelType");
    add!ChannelState("channelState");
    add!UserRole("userRole");
    res.headers["Cache-Control"] = "public, max-age=3600";
    res.writeJsonBody(j, 200);
  }
}
