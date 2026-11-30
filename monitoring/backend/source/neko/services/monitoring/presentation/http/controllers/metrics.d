/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Metric data points.
///
///   POST {api}/metrics                    push one point                     (scope Ingest)
///   POST {api}/metrics/batch              {"metrics": [...]} or [...]        (scope Ingest)
///   GET  {api}/metrics?resourceId&name&from&to&top&skip&order=asc|desc       (scope Read)
///   GET  {api}/metrics/summary?resourceId&name&from&to                       (scope Read)
///   GET  {api}/metrics/latest?resourceId                                     (scope Read)
///   GET  {api}/metrics/:id                                                   (scope Read)
module neko.monitoring.presentation.http.controllers.metrics;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports.usecases;
import neko.monitoring.presentation.http.support;
import neko.monitoring.presentation.http.security;

@safe:

class MetricController {
  private IMetricUseCase metrics;
  private RequestAuthenticator auth;
  private string basePath;

  this(IMetricUseCase metrics, RequestAuthenticator auth, string apiPath) {
    this.metrics = metrics;
    this.auth = auth;
    this.basePath = apiPath ~ "/metrics";
  }

  void registerRoutes(URLRouter router) {
    router.post(basePath, &push);
    router.post(basePath ~ "/batch", &pushBatch);
    router.get(basePath, &query);
    router.get(basePath ~ "/summary", &summary);
    router.get(basePath ~ "/latest", &latest);
    router.get(basePath ~ "/:id", &get);
  }

  void push(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, metrics.push(principal, readBody!PushMetricRequest(req)), 201);
    });
  }

  void pushBatch(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () @trusted {
      auto principal = auth.require(req);
      auto body = req.json;
      Json list = body.type == Json.Type.object ? body["metrics"] : body;
      if (list.type != Json.Type.array)
        throw new ValidationException(`Expected a JSON array or {"metrics": [...]}`);
      // malformed items are reported per index like business validation errors
      PushMetricRequest[] requests;
      size_t[] originalIndex;
      BatchError[] parseErrors;
      size_t i;
      foreach (item; list) {
        try {
          if (item.type != Json.Type.object)
            throw new ValidationException("metric must be a JSON object");
          requests ~= overlay!PushMetricRequest(item);
          originalIndex ~= i;
        } catch (ValidationException e) {
          parseErrors ~= BatchError(i, e.msg);
        }
        i++;
      }
      auto result = metrics.pushBatch(principal, requests);
      foreach (ref e; result.errors)
        e.index = originalIndex[e.index];
      result.rejected += parseErrors.length;
      result.errors = parseErrors ~ result.errors;
      sendJson(res, result);
    });
  }

  void query(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      MetricQuery q;
      q.resourceId = MonitoredResourceId(req.query.get("resourceId", ""));
      q.name = req.query.get("name", "");
      q.fromTime = queryLong(req, "from");
      q.toTime = queryLong(req, "to");
      q.limit = cast(size_t) queryLong(req, "top", 500);
      q.offset = cast(size_t) queryLong(req, "skip", 0);
      q.ascending = req.query.get("order", "desc") == "asc";
      auto page = metrics.query(principal, q);
      sendList(res, page.items, page.total);
    });
  }

  void summary(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendJson(res, metrics.summary(principal, req.query.get("resourceId", ""), req.query.get("name", ""),
          queryLong(req, "from"), queryLong(req, "to")));
    });
  }

  void latest(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = auth.require(req);
      sendList(res, metrics.latest(principal, req.query.get("resourceId", "")));
    });
  }

  void get(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () { sendJson(res, metrics.get(auth.require(req), req.params["id"])); });
  }
}
