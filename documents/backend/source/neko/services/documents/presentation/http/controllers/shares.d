/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Shares:
///   GET    {api}/shares[?documentId=]
///   POST   {api}/shares                    {documentId, shareType, sharedWith, permissionLevel, expiresAt, note}
///   POST   {api}/shares/:id/revoke
///   DELETE {api}/shares/:id
/// Anonymous link access (token from the create response, never stored in clear):
///   GET    {api}/public/shares/:token
///   GET    {api}/public/shares/:token/content
module neko.services.documents.presentation.http.controllers.shares;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class ShareController {
  private IShareUseCase shares;
  private RequestAuthenticator auth;
  private string api;
  private RateLimiter limiter;

  this(IShareUseCase shares, RequestAuthenticator auth, string apiPath) {
    this.shares = shares;
    this.auth = auth;
    this.api = apiPath;
    this.limiter = new RateLimiter(120, 60_000);
  }

  void registerRoutes(URLRouter router) {
    router.get(api ~ "/shares", &list);
    router.post(api ~ "/shares", &create);
    router.post(api ~ "/shares/:id/revoke", &revoke);
    router.delete_(api ~ "/shares/:id", &remove);
    router.get(api ~ "/public/shares/:token", &resolve);
    router.get(api ~ "/public/shares/:token/content", &downloadShared);
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, shares.list(auth.require(req), req.query.get("documentId", ""))); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto created = shares.create(principal, readBody!ShareInput(req));
      auto j = serializeToJson(created.share);
      if (created.token.length > 0) {
        j["token"] = created.token;
        j["url"] = api ~ "/public/shares/" ~ created.token ~ "/content";
      }
      res.headers["Cache-Control"] = "no-store";
      sendJson(res, j, 201);
    });
  }

  void revoke(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, shares.revoke(auth.require(req), req.params["id"])); });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      shares.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void resolve(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      throttle(req);
      res.headers["Cache-Control"] = "no-store";
      res.headers["Referrer-Policy"] = "no-referrer";
      sendJson(res, shares.resolve(req.params["token"]));
    });
  }

  void downloadShared(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      throttle(req);
      auto c = shares.downloadShared(req.params["token"]);
      sendContent(res, c.fileName, c.mimeType, c.checksum, c.versionLabel, c.data, queryBool(req, "inline"));
    });
  }

  private void throttle(HTTPServerRequest req) {
    if (!limiter.allow(clientAddressOf(req), nowMillis()))
      throw new HTTPStatusException(429, "Too many requests, try again in a minute");
  }
}
