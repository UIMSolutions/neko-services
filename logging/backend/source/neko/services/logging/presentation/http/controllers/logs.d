/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Log ingestion and search.
///
///   POST {api}/logs            single entry                 (scope Ingest)
///   POST {api}/logs/batch      [entries] or {"entries": []} (scope Ingest)
///   GET  {api}/logs            search (q, level, exactLevel, streamId, traceId, correlationId,
///                              source, component, tag, from, to, top, skip, order=asc)
///   GET  {api}/logs/:id
///   GET  {api}/search          alias of GET {api}/logs
module neko.services.logging.presentation.http.controllers.logs;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;

@safe:

class LogController {
  private ILogIngestionUseCase ingestion;
  private ILogSearchUseCase search;
  private RequestAuthenticator auth;
  private string api;

  this(ILogIngestionUseCase ingestion, ILogSearchUseCase search, RequestAuthenticator auth, string apiPath) {
    this.ingestion = ingestion;
    this.search = search;
    this.auth = auth;
    this.api = apiPath;
  }

  void registerRoutes(URLRouter router) {
    router.post(api ~ "/logs", &ingest);
    router.post(api ~ "/logs/batch", &ingestBatch);
    router.get(api ~ "/logs", &query);
    router.get(api ~ "/search", &query);
    router.get(api ~ "/logs/:id", &get);
  }

  void ingest(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto entry = ingestion.ingest(principal, readBody!IngestLogRequest(req));
      if (entry.id.isEmpty) {
        auto j = Json.emptyObject;
        j["dropped"] = true;
        res.writeJsonBody(j, 202);
      } else
        sendJson(res, entry, 201);
    });
  }

  void ingestBatch(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () @trusted {
      auto principal = auth.require(req);
      auto body = req.json;
      if (body.type == Json.Type.object)
        body = body["entries"];
      if (body.type != Json.Type.array)
        throw new ValidationException("Expected a JSON array or {\"entries\": [...]}");
      IngestLogRequest[] requests;
      foreach (item; body)
        requests ~= overlay!IngestLogRequest(item);
      auto result = ingestion.ingestBatch(principal, requests);
      sendJson(res, result, result.rejected > 0 && result.accepted == 0 ? 400 : 200);
    });
  }

  void query(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      auto page = search.search(principal, queryFrom(req));
      sendList(res, page.items, page.total);
    });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, search.get(auth.require(req), req.params["id"])); });
  }

  static LogQuery queryFrom(HTTPServerRequest req) {
    auto p = req.query;
    LogQuery q;
    q.text = p.get("q", "");
    auto level = p.get("level", "");
    if (level.length > 0)
      q.minLevel = level.toLogLevel(LogLevel.trace);
    q.exactLevel = p.get("exactLevel", "");
    q.streamId = LogStreamId(p.get("streamId", ""));
    q.traceId = TraceId(p.get("traceId", ""));
    q.correlationId = p.get("correlationId", "");
    q.source = p.get("source", "");
    q.componentName = p.get("component", "");
    q.tag = p.get("tag", "");
    q.fromTime = queryLong(req, "from");
    q.toTime = queryLong(req, "to");
    q.limit = cast(size_t) queryLong(req, "top", queryLong(req, "limit", 100));
    q.offset = cast(size_t) queryLong(req, "skip", queryLong(req, "offset", 0));
    q.ascending = p.get("order", "desc") == "asc";
    return q;
  }
}
