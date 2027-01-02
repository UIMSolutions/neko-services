/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Generic CRUD adapter for configuration aggregates:
///   GET {path}, POST {path}, GET/PUT/PATCH/DELETE {path}/:id
///
/// PUT and PATCH both merge the body onto the stored value.
module neko.services.logging.presentation.http.controllers.resources;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;

@safe:

class ResourceController(T) {
  private IResourceUseCase!T useCase;
  private RequestAuthenticator auth;
  private string basePath;

  this(IResourceUseCase!T useCase, RequestAuthenticator auth, string basePath) {
    this.useCase = useCase;
    this.auth = auth;
    this.basePath = basePath;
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
    respond(res, () { sendList(res, useCase.list(auth.require(req))); });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, useCase.get(auth.require(req), req.params["id"])); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, useCase.create(principal, readBody!T(req)), 201);
    });
  }

  void update(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto id = req.params["id"];
      auto current = serializeToJson(useCase.get(principal, id));
      sendJson(res, useCase.update(principal, id, readBody!T(req, current)));
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      useCase.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
