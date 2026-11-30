/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Distributed tracing.
///
///   POST {api}/traces/spans         single span   (scope Ingest)
///   POST {api}/traces/spans/batch   [spans]       (scope Ingest)
///   GET  {api}/traces?top=50        recent traces (summaries)
///   GET  {api}/traces/:traceId      all spans of a trace
module neko.services.logging.presentation.http.controllers.traces;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;

@safe:

class TraceController {
  private ITraceUseCase traces;
  private RequestAuthenticator auth;
  private string basePath;

  this(ITraceUseCase traces, RequestAuthenticator auth, string apiPath) {
    this.traces = traces;
    this.auth = auth;
    this.basePath = apiPath ~ "/traces";
  }

  void registerRoutes(URLRouter router) {
    router.post(basePath ~ "/spans", &ingest);
    router.post(basePath ~ "/spans/batch", &ingestBatch);
    router.get(basePath, &recent);
    router.get(basePath ~ "/:traceId", &trace);
  }

  void ingest(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, traces.ingest(principal, readBody!IngestSpanRequest(req)), 201);
    });
  }

  void ingestBatch(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () @trusted {
      auto principal = auth.require(req);
      auto body = req.json;
      if (body.type == Json.Type.object)
        body = body["spans"];
      if (body.type != Json.Type.array)
        throw new ValidationException("Expected a JSON array or {\"spans\": [...]}");
      IngestSpanRequest[] requests;
      foreach (item; body)
        requests ~= overlay!IngestSpanRequest(item);
      sendJson(res, traces.ingestBatch(principal, requests));
    });
  }

  void recent(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendList(res, traces.recentTraces(principal, cast(size_t) queryLong(req, "top", 50)));
    });
  }

  void trace(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendList(res, traces.trace(auth.require(req), req.params["traceId"])); });
  }
}
