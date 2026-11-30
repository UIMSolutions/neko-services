/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// User administration (scope Admin): CRUD {api}/users
module neko.services.documents.presentation.http.controllers.users;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class UserController {
  private IUserManagementUseCase users;
  private RequestAuthenticator auth;
  private string basePath;

  this(IUserManagementUseCase users, RequestAuthenticator auth, string apiPath) {
    this.users = users;
    this.auth = auth;
    this.basePath = apiPath ~ "/users";
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &list);
    router.post(basePath, &create);
    router.get(basePath ~ "/:id", &get);
    router.put(basePath ~ "/:id", &update);
    router.patch(basePath ~ "/:id", &update);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, users.list(auth.require(req))); });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, users.get(auth.require(req), req.params["id"])); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, users.create(principal, readBody!CreateUserRequest(req)), 201);
    });
  }

  void update(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto body = bodyObject(req);
      // accept a JSON boolean for isActive
      if (body["isActive"].type == Json.Type.bool_)
        body["isActive"] = body["isActive"].get!bool ? "true" : "false";
      sendJson(res, users.update(principal, req.params["id"], overlay!UpdateUserRequest(body)));
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      users.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
