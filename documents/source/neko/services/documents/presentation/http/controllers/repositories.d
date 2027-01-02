/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repositories:
///   GET    {api}/repositories
///   POST   {api}/repositories                       (scope Admin)
///   GET    {api}/repositories/:id
///   PUT|PATCH {api}/repositories/:id                 (admin on repository)
///   DELETE {api}/repositories/:id[?force=true]       (owner on repository)
///   POST   {api}/repositories/:id/{activate|deactivate|archive}
module neko.services.documents.presentation.http.controllers.repositories;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class RepositoryController {
  private IRepositoryUseCase repositories;
  private RequestAuthenticator auth;
  private string basePath;

  this(IRepositoryUseCase repositories, RequestAuthenticator auth, string apiPath) {
    this.repositories = repositories;
    this.auth = auth;
    this.basePath = apiPath ~ "/repositories";
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &list);
    router.post(basePath, &create);
    router.post(basePath ~ "/:id/activate", &activate);
    router.post(basePath ~ "/:id/deactivate", &deactivate);
    router.post(basePath ~ "/:id/archive", &archive);
    router.get(basePath ~ "/:id", &get);
    router.put(basePath ~ "/:id", &update);
    router.patch(basePath ~ "/:id", &update);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, repositories.list(auth.require(req))); });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, repositories.get(auth.require(req), req.params["id"])); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, repositories.create(principal, readBody!RepositoryInput(req)), 201);
    });
  }

  void update(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto id = req.params["id"];
      auto current = serializeToJson(repositories.get(principal, id));
      sendJson(res, repositories.update(principal, id, patchInput!RepositoryInput(bodyObject(req), current)));
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      repositories.remove(auth.require(req), req.params["id"], queryBool(req, "force"));
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void activate(HTTPServerRequest req, HTTPServerResponse res) {
    setStatus(req, res, RepositoryStatus.active);
  }

  void deactivate(HTTPServerRequest req, HTTPServerResponse res) {
    setStatus(req, res, RepositoryStatus.inactive);
  }

  void archive(HTTPServerRequest req, HTTPServerResponse res) {
    setStatus(req, res, RepositoryStatus.archived);
  }

  private void setStatus(HTTPServerRequest req, HTTPServerResponse res, RepositoryStatus status) {
    respond(res, () { sendJson(res, repositories.setStatus(auth.require(req), req.params["id"], status)); });
  }
}
