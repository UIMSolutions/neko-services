/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Overview, health, value helps and administrative operations.
///
///   GET  {api}/health            public liveness / readiness
///   GET  {api}/overview          dashboard KPIs                   (scope Read)
///   GET  {api}/meta/enums        allowed values of all enumerations (public)
///   POST {api}/admin/retention   run retention for the caller's tenant now (scope Admin)
module neko.services.logging.presentation.http.controllers.system;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.logging.domain;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;

@safe:

class SystemController {
  private IOverviewUseCase overview;
  private IRetentionUseCase retention;
  private RequestAuthenticator auth;
  private string api;
  private Json info;
  private long startedAt;

  this(IOverviewUseCase overview, IRetentionUseCase retention, RequestAuthenticator auth, string apiPath, Json info) {
    this.overview = overview;
    this.retention = retention;
    this.auth = auth;
    this.api = apiPath;
    this.info = info;
    this.startedAt = nowMillis();
  }

  void registerRoutes(URLRouter router) {
    router.get(api ~ "/health", &health);
    router.get(api ~ "/overview", &summary);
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
    respond(res, () { sendJson(res, overview.summary(auth.require(req))); });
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

    add!LogLevel("logLevel");
    add!SpanKind("spanKind");
    add!SpanStatus("spanStatus");
    add!AlertCondition("alertCondition");
    add!ThresholdOperator("thresholdOperator");
    add!AlertSeverity("alertSeverity");
    add!AlertState("alertState");
    add!ChannelType("channelType");
    add!ChannelState("channelState");
    add!PipelineSourceType("pipelineSourceType");
    add!PipelineFormat("pipelineFormat");
    add!ProcessorType("processorType");
    add!LogSourceType("logSourceType");
    add!DataType("dataType");
    add!PanelType("panelType");
    add!UserRole("userRole");
    res.headers["Cache-Control"] = "public, max-age=3600";
    res.writeJsonBody(j, 200);
  }
}
