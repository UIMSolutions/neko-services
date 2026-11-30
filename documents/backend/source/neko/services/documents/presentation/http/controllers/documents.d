/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Documents and their content:
///   GET    {api}/documents?q=&repositoryId=&folderId=&recursive=&status=&tag=&checkedOutBy=me&includeArchived=&orderBy=&top=&skip=
///   POST   {api}/documents                               JSON metadata (draft / link / reference)
///   POST   {api}/documents/upload?repositoryId=&folderId=&fileName=&description=&comment=   raw body → new document
///   GET    {api}/documents/:id
///   PUT|PATCH {api}/documents/:id
///   DELETE {api}/documents/:id
///   POST   {api}/documents/:id/move                      {repositoryId?, folderId}
///   POST   {api}/documents/:id/{archive|unarchive|checkout|cancel-checkout}
///   POST   {api}/documents/:id/checkin[?fileName=&major=&comment=]   optional raw body = new version
///   PUT|POST {api}/documents/:id/content?fileName=&major=&comment=   raw body = new version
///   GET    {api}/documents/:id/content[?version=<id>&inline=true]
///   GET    {api}/documents/:id/versions
///   GET    {api}/documents/:id/versions/:versionId/content
///   POST   {api}/documents/:id/versions/:versionId/restore   {comment?}
module neko.services.documents.presentation.http.controllers.documents;

import std.string : strip;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class DocumentController {
  private IDocumentUseCase documents;
  private IVersionUseCase versions;
  private RequestAuthenticator auth;
  private string basePath;
  private long maxUploadBytes;

  this(IDocumentUseCase documents, IVersionUseCase versions, RequestAuthenticator auth, string apiPath, long maxUploadBytes) {
    this.documents = documents;
    this.versions = versions;
    this.auth = auth;
    this.basePath = apiPath ~ "/documents";
    this.maxUploadBytes = maxUploadBytes;
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &search);
    router.post(basePath, &create);
    router.post(basePath ~ "/upload", &uploadNew);
    router.post(basePath ~ "/:id/move", &move);
    router.post(basePath ~ "/:id/archive", &archive);
    router.post(basePath ~ "/:id/unarchive", &unarchive);
    router.post(basePath ~ "/:id/checkout", &checkOut);
    router.post(basePath ~ "/:id/checkin", &checkIn);
    router.post(basePath ~ "/:id/cancel-checkout", &cancelCheckOut);
    router.put(basePath ~ "/:id/content", &uploadVersion);
    router.post(basePath ~ "/:id/content", &uploadVersion);
    router.get(basePath ~ "/:id/content", &download);
    router.get(basePath ~ "/:id/versions", &listVersions);
    router.get(basePath ~ "/:id/versions/:versionId/content", &downloadVersion);
    router.post(basePath ~ "/:id/versions/:versionId/restore", &restore);
    router.get(basePath ~ "/:id", &get);
    router.put(basePath ~ "/:id", &update);
    router.patch(basePath ~ "/:id", &update);
    router.delete_(basePath ~ "/:id", &remove);
  }

  void search(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto p = req.query;
      DocumentQuery q;
      q.text = p.get("q", "");
      q.repositoryId = p.get("repositoryId", "");
      q.folderId = p.get("folderId", "");
      q.recursive = queryBool(req, "recursive");
      q.status = p.get("status", "");
      q.tag = p.get("tag", "");
      q.includeArchived = queryBool(req, "includeArchived");
      auto by = p.get("checkedOutBy", "");
      q.checkedOutBy = by == "me" ? principal.userId.value : by;
      q.orderBy = p.get("orderBy", "name");
      auto top = queryLong(req, "top", 200);
      q.limit = top <= 0 || top > 1_000 ? 1_000 : cast(size_t) top;
      auto skip = queryLong(req, "skip", 0);
      q.offset = skip < 0 ? 0 : cast(size_t) skip;
      auto page = documents.search(principal, q);
      sendList(res, page.items, page.total);
    });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, documents.get(auth.require(req), req.params["id"])); });
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, documents.create(principal, readBody!DocumentInput(req)), 201);
    });
  }

  void update(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto id = req.params["id"];
      auto current = serializeToJson(documents.get(principal, id));
      sendJson(res, documents.update(principal, id, patchInput!DocumentInput(bodyObject(req), current)));
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      documents.remove(auth.require(req), req.params["id"]);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void move(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto body = bodyObject(req);
      sendJson(res, documents.move(principal, req.params["id"], body["repositoryId"].opt!string(""),
          body["folderId"].opt!string("")));
    });
  }

  void archive(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, documents.archive(auth.require(req), req.params["id"])); });
  }

  void unarchive(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, documents.unarchive(auth.require(req), req.params["id"])); });
  }

  // ── content & versions ──────────────────────────────────────────────────

  void uploadNew(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto r = uploadRequest(req, "");
      r.repositoryId = req.query.get("repositoryId", "");
      r.folderId = req.query.get("folderId", "");
      r.description = req.query.get("description", "");
      sendJson(res, versions.upload(principal, r), 201);
    });
  }

  void uploadVersion(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, versions.upload(principal, uploadRequest(req, req.params["id"])));
    });
  }

  void checkOut(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, versions.checkOut(auth.require(req), req.params["id"])); });
  }

  void checkIn(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, versions.checkIn(principal, uploadRequest(req, req.params["id"], true)));
    });
  }

  void cancelCheckOut(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, versions.cancelCheckOut(auth.require(req), req.params["id"])); });
  }

  void download(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto c = versions.download(auth.require(req), req.params["id"], req.query.get("version", ""));
      sendContent(res, c.fileName, c.mimeType, c.checksum, c.versionLabel, c.data, queryBool(req, "inline"));
    });
  }

  void downloadVersion(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto c = versions.download(auth.require(req), req.params["id"], req.params["versionId"]);
      sendContent(res, c.fileName, c.mimeType, c.checksum, c.versionLabel, c.data, queryBool(req, "inline"));
    });
  }

  void listVersions(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, versions.list(auth.require(req), req.params["id"])); });
  }

  void restore(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto body = req.json;
      auto comment = body.type == Json.Type.object ? body["comment"].opt!string("") : "";
      sendJson(res, versions.restore(principal, req.params["id"], req.params["versionId"], comment));
    });
  }

  private UploadRequest uploadRequest(HTTPServerRequest req, string documentId, bool optionalBody = false) {
    UploadRequest r;
    r.documentId = documentId;
    r.fileName = req.query.get("fileName", req.headers.get("X-File-Name", ""));
    r.mimeType = req.headers.get("Content-Type", "").strip;
    r.majorVersion = queryBool(req, "major");
    r.comment = req.query.get("comment", "");
    auto declared = req.headers.get("Content-Length", "");
    if (!optionalBody || (declared.length > 0 && declared != "0") || req.headers.get("Transfer-Encoding", "").length > 0)
      r.data = readRawBody(req, maxUploadBytes);
    // strip parameters such as "; charset=utf-8"
    import std.string : indexOf;

    auto semi = r.mimeType.indexOf(';');
    if (semi >= 0)
      r.mimeType = r.mimeType[0 .. semi].strip;
    return r;
  }
}
