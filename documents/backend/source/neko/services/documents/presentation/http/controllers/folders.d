/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Folders and browsing:
///   GET    {api}/browse?repositoryId=&folderId=          contents + breadcrumbs
///   GET    {api}/folders?repositoryId=&parentFolderId=&all=true
///   POST   {api}/folders                                  {repositoryId, parentFolderId?, name, description?}
///   GET    {api}/folders/:id
///   PUT|PATCH {api}/folders/:id                            {name?, description?}
///   POST   {api}/folders/:id/move                         {parentFolderId}
///   DELETE {api}/folders/:id[?recursive=true]
module neko.services.documents.presentation.http.controllers.folders;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class FolderController {
  private IFolderUseCase folders;
  private RequestAuthenticator auth;
  private string api;

  this(IFolderUseCase folders, RequestAuthenticator auth, string apiPath) {
    this.folders = folders;
    this.auth = auth;
    this.api = apiPath;
  }

  void registerRoutes(URLRouter router) {
    router.get(api ~ "/browse", &browse);
    router.get(api ~ "/folders", &list);
    router.post(api ~ "/folders", &create);
    router.post(api ~ "/folders/:id/move", &move);
    router.get(api ~ "/folders/:id", &get);
    router.put(api ~ "/folders/:id", &update);
    router.patch(api ~ "/folders/:id", &update);
    router.delete_(api ~ "/folders/:id", &remove);
  }

  void browse(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      sendJson(res, folders.browse(auth.require(req), req.query.get("repositoryId", ""), req.query.get("folderId", "")));
    });
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      sendList(res, folders.list(auth.require(req), req.query.get("repositoryId", ""),
          req.query.get("parentFolderId", ""), queryBool(req, "all")));
    });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, folders.get(auth.require(req), req.params["id"])); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, folders.create(principal, readBody!FolderInput(req)), 201);
    });
  }

  void update(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto id = req.params["id"];
      auto current = serializeToJson(folders.get(principal, id));
      sendJson(res, folders.update(principal, id, patchInput!FolderInput(bodyObject(req), current)));
    });
  }

  void move(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto body = bodyObject(req);
      sendJson(res, folders.move(principal, req.params["id"], body["parentFolderId"].opt!string("")));
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      folders.remove(auth.require(req), req.params["id"], queryBool(req, "recursive"));
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }
}
