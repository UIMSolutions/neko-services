/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Permissions (access control entries):
///   GET    {api}/permissions[?resourceType=&resourceId=]
///   POST   {api}/permissions                 {resourceType, resourceId, userName, level}  (upsert)
///   DELETE {api}/permissions/:id
///   GET    {api}/permissions/effective?resourceType=&resourceId=   caller's effective level
module neko.services.documents.presentation.http.controllers.permissions;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class PermissionController {
  private IPermissionUseCase permissions;
  private RequestAuthenticator auth;
  private string basePath;

  this(IPermissionUseCase permissions, RequestAuthenticator auth, string apiPath) {
    this.permissions = permissions;
    this.auth = auth;
    this.basePath = apiPath ~ "/permissions";
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &list);
    router.post(basePath, &grant);
    router.get(basePath ~ "/effective", &effective);
    router.delete_(basePath ~ "/:id", &revoke);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      sendList(res, permissions.list(auth.require(req), req.query.get("resourceType", ""), req.query.get("resourceId", "")));
    });
  }

  void grant(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, permissions.grant(principal, readBody!PermissionInput(req)), 201);
    });
  }

  void revoke(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      permissions.revoke(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void effective(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      sendJson(res, permissions.effective(auth.require(req), req.query.get("resourceType", ""),
          req.query.get("resourceId", "")));
    });
  }
}
