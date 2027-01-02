/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Personal favorites:
///   GET    {api}/favorites
///   POST   {api}/favorites          {resourceType, resourceId}   (idempotent)
///   DELETE {api}/favorites/:id
module neko.services.documents.presentation.http.controllers.favorites;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class FavoriteController {
  private IFavoriteUseCase favorites;
  private RequestAuthenticator auth;
  private string basePath;

  this(IFavoriteUseCase favorites, RequestAuthenticator auth, string apiPath) {
    this.favorites = favorites;
    this.auth = auth;
    this.basePath = apiPath ~ "/favorites";
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &list);
    router.post(basePath, &add);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, favorites.list(auth.require(req))); });
  }

  void add(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto body = bodyObject(req);
      sendJson(res, favorites.add(principal, body["resourceType"].opt!string(""), body["resourceId"].opt!string("")), 201);
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      favorites.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
