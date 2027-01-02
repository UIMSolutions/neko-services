/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Alerts.
///
///   GET    {api}/alerts?state=open|acknowledged|resolved|active
///   GET    {api}/alerts/:id
///   POST   {api}/alerts/:id/acknowledge
///   POST   {api}/alerts/:id/resolve
///   DELETE {api}/alerts/:id
module neko.services.logging.presentation.http.controllers.alerts;

import vibe.http.router;
import vibe.http.server;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;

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
    router.get(basePath ~ "/:id", &get);
    router.post(basePath ~ "/:id/acknowledge", &acknowledge);
    router.post(basePath ~ "/:id/resolve", &resolve);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, alerts.list(auth.require(req), req.query.get("state", ""))); });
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

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      alerts.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
