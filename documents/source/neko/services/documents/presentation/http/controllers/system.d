/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Health, dashboard and value helps.
///
///   GET  {api}/health          public liveness / readiness
///   GET  {api}/dashboard       key figures of the caller (authenticated)
///   GET  {api}/meta/enums      allowed values of all enumerations (public)
///   GET  {api}/meta/limits     upload / sharing limits (public)
module neko.services.documents.presentation.http.controllers.system;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class SystemController {
  private IDashboardUseCase dashboard;
  private RequestAuthenticator auth;
  private string api;
  private Json info;
  private long startedAt;

  this(IDashboardUseCase dashboard, RequestAuthenticator auth, string apiPath, Json info) {
    this.dashboard = dashboard;
    this.auth = auth;
    this.api = apiPath;
    this.info = info;
    this.startedAt = nowMillis();
  }

  void registerRoutes(URLRouter router) {
    router.get(api ~ "/health", &health);
    router.get(api ~ "/dashboard", &summary);
    router.get(api ~ "/meta/enums", &enums);
    router.get(api ~ "/meta/limits", &limits);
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

  void limits(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    j["maxUploadBytes"] = info["maxUploadBytes"];
    j["linkSharesEnabled"] = info["linkSharesEnabled"];
    j["maxLinkShareDays"] = info["maxLinkShareDays"];
    res.writeJsonBody(j, 200);
  }

  void enums(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    void add(E)(string name) {
      j[name] = serializeToJson(memberValues!E);
    }

    add!RepositoryStatus("repositoryStatus");
    add!DocumentStatus("documentStatus");
    add!VersionStatus("versionStatus");
    add!ContentCategory("contentCategory");
    add!PermissionLevel("permissionLevel");
    add!ResourceType("resourceType");
    add!ShareType("shareType");
    add!ShareStatus("shareStatus");
    add!UserRole("userRole");
    res.headers["Cache-Control"] = "public, max-age=3600";
    res.writeJsonBody(j, 200);
  }
}
