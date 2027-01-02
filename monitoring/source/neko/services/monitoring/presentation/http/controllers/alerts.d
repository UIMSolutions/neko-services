/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Alerts.
///
///   GET    {api}/alerts?state=open|acknowledged|resolved|active&severity&resourceId&source
///   GET    {api}/alerts/:id
///   POST   {api}/alerts/:id/acknowledge
///   POST   {api}/alerts/:id/resolve
///   POST   {api}/alerts/evaluate          evaluate all rules of the tenant now
///   DELETE {api}/alerts/:id
module neko.monitoring.presentation.http.controllers.alerts;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.monitoring.application.dtos;
import neko.monitoring.ports.usecases;
import neko.monitoring.presentation.http.support;
import neko.monitoring.presentation.http.security;

@safe:

class AlertController {
  private IAlertUseCase alerts;
  private RequestAuthenticator auth;
  private string basePath;

  this(IAlertUseCase alerts, RequestAuthenticator auth, string apiPath) {
    this.alerts = alerts;
    this.auth = auth;
    this.basePath = apiPath ~ "/alerts";
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &list);
    router.post(basePath ~ "/evaluate", &evaluate);
    router.get(basePath ~ "/:id", &get);
    router.post(basePath ~ "/:id/acknowledge", &acknowledge);
    router.post(basePath ~ "/:id/resolve", &resolve);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      AlertFilter f;
      f.state = req.query.get("state", "");
      f.severity = req.query.get("severity", "");
      f.resourceId = req.query.get("resourceId", "");
      f.source = req.query.get("source", "");
      sendList(res, alerts.list(auth.require(req), f));
    });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, alerts.get(auth.require(req), req.params["id"])); });
  }

  void acknowledge(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, alerts.acknowledge(auth.require(req), req.params["id"])); });
  }

  void resolve(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, alerts.resolve(auth.require(req), req.params["id"])); });
  }

  void evaluate(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto j = Json.emptyObject;
      j["alertsRaisedOrUpdated"] = alerts.evaluateNow(auth.require(req));
      res.writeJsonBody(j, 200);
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      alerts.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
