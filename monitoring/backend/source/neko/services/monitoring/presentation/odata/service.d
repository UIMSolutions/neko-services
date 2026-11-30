/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Read-only OData v4 service for the SAP Fiori UI.
///
///   GET {odata}/                      service document          (public)
///   GET {odata}/$metadata             CSDL                      (public)
///   GET {odata}/<Set>[?$filter&$orderby&$top&$skip&$count&$select]
///   GET {odata}/<Set>/$count
///   GET {odata}/<Set>('<key>')
///
/// Entity sets: MonitoredResources, MetricDefinitions, Metrics, HealthChecks,
/// HealthCheckResults, AlertRules, Alerts, NotificationChannels. Changes go
/// through the REST API (/api/v1).
module neko.monitoring.presentation.odata.service;

import std.algorithm : canFind, map;
import std.array : appender, array;
import std.conv : to;
import std.string : indexOf, startsWith, endsWith;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import vibe.textfilter.urlencode : urlDecode;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports.usecases;
import neko.monitoring.presentation.http.support;
import neko.monitoring.presentation.http.security;
import neko.monitoring.presentation.odata.model;
import neko.monitoring.presentation.odata.query;

@safe:

enum schemaNamespace = "neko.monitoring";

/// Result of fetching an entity set; `complete` = filtering/paging already applied.
struct FetchResult {
  Json[] rows;
  size_t total;
  bool complete;
}

alias Fetcher = FetchResult delegate(const Principal p, const ref ODataQuery q, bool int64AsString) @safe;
alias Getter = Json delegate(const Principal p, string key, bool int64AsString) @safe;

struct EntitySet {
  string name;
  string typeName;
  string key;
  EdmProperty[] properties;
  Fetcher fetch;
  Getter get;
}

class MonitoringODataService {
  private EntitySet[] sets;
  private RequestAuthenticator auth;
  private string basePath;
  private string metadataXml;

  this(RequestAuthenticator auth, string basePath, IMetricUseCase metrics, IHealthCheckUseCase checkExecution,
      IAlertUseCase alerts, IResourceUseCase!MonitoredResource resources,
      IResourceUseCase!MetricDefinition definitions, IResourceUseCase!HealthCheck checks,
      IResourceUseCase!AlertRule rules, IResourceUseCase!NotificationChannel channels) {
    this.auth = auth;
    this.basePath = basePath;

    sets ~= resourceSet!MonitoredResource("MonitoredResources", "MonitoredResource", resources);
    sets ~= resourceSet!MetricDefinition("MetricDefinitions", "MetricDefinition", definitions);

    // Metrics: $filter on resourceId / name / timestamp and $orderby=timestamp are pushed down
    auto metricProps = edmProperties!Metric("id");
    sets ~= EntitySet("Metrics", "Metric", "id", metricProps,
      (const Principal p, const ref ODataQuery q, bool i64) {
        MetricQuery mq;
        bool complete = toMetricQuery(q, mq);
        if (!complete) {
          mq.offset = 0;
          mq.limit = 10_000;
        }
        auto page = metrics.query(p, mq);
        return FetchResult(page.items.map!(m => toEntity(m, metricProps, i64)).array, page.total, complete);
      },
      (const Principal p, string key, bool i64) => toEntity(metrics.get(p, key), metricProps, i64));

    sets ~= resourceSet!HealthCheck("HealthChecks", "HealthCheck", checks);

    auto resultProps = edmProperties!HealthCheckResult("id");
    sets ~= EntitySet("HealthCheckResults", "HealthCheckResult", "id", resultProps,
      (const Principal p, const ref ODataQuery q, bool i64) =>
        FetchResult(checkExecution.recentResults(p, 10_000).map!(r => toEntity(r, resultProps, i64)).array),
      (const Principal p, string key, bool i64) {
        foreach (r; checkExecution.recentResults(p, 10_000))
          if (r.id.value == key)
            return toEntity(r, resultProps, i64);
        throw new NotFoundException("Health check result", key);
      });

    sets ~= resourceSet!AlertRule("AlertRules", "AlertRule", rules);

    auto alertProps = edmProperties!Alert("id");
    sets ~= EntitySet("Alerts", "Alert", "id", alertProps,
      (const Principal p, const ref ODataQuery q, bool i64) =>
        FetchResult(alerts.list(p, AlertFilter.init).map!(a => toEntity(a, alertProps, i64)).array),
      (const Principal p, string key, bool i64) => toEntity(alerts.get(p, key), alertProps, i64));

    sets ~= resourceSet!NotificationChannel("NotificationChannels", "NotificationChannel", channels);

    metadataXml = buildMetadata();
  }

  void registerRoutes(URLRouter router) {
    router.get(basePath, &serviceDocument);
    router.get(basePath ~ "/", &serviceDocument);
    router.get(basePath ~ "/$metadata", &metadata);
    router.get(basePath ~ "/*", &dispatch);
  }

  private EntitySet resourceSet(T)(string name, string typeName, IResourceUseCase!T useCase) {
    auto props = edmProperties!T("id");
    return EntitySet(name, typeName, "id", props,
      (const Principal p, const ref ODataQuery q, bool i64) =>
        FetchResult(useCase.list(p).map!(v => toEntity(v, props, i64)).array),
      (const Principal p, string key, bool i64) => toEntity(useCase.get(p, key), props, i64));
  }

  void serviceDocument(HTTPServerRequest req, HTTPServerResponse res) {
    auto value = Json.emptyArray;
    foreach (s; sets) {
      auto j = Json.emptyObject;
      j["name"] = s.name;
      j["kind"] = "EntitySet";
      j["url"] = s.name;
      value ~= j;
    }
    auto body = Json.emptyObject;
    body["@odata.context"] = basePath ~ "/$metadata";
    body["value"] = value;
    odataHeaders(res, false);
    res.writeJsonBody(body, 200, res.headers["Content-Type"]);
  }

  void metadata(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["OData-Version"] = "4.0";
    res.writeBody(metadataXml, "application/xml");
  }

  void dispatch(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () @trusted {
      auto path = urlDecode(req.requestPath.toString);
      if (!path.startsWith(basePath ~ "/"))
        throw new NotFoundException("Resource", path);
      auto resource = path[basePath.length + 1 .. $];

      bool countOnly = resource.endsWith("/$count");
      if (countOnly)
        resource = resource[0 .. $ - "/$count".length];

      string key;
      auto paren = resource.indexOf('(');
      if (paren > 0 && resource.endsWith(")")) {
        key = resource[paren + 1 .. $ - 1];
        auto eq = key.indexOf('=');
        if (eq >= 0)
          key = key[eq + 1 .. $];
        if (key.length >= 2 && key[0] == '\'' && key[$ - 1] == '\'')
          key = key[1 .. $ - 1];
        resource = resource[0 .. paren];
      }

      EntitySet* set;
      foreach (ref s; sets)
        if (s.name == resource)
          set = &s;
      if (set is null)
        throw new NotFoundException("Entity set", resource);

      auto principal = auth.require(req);
      bool i64 = int64AsString(req);

      if (key.length > 0) {
        auto entity = set.get(principal, key, i64);
        entity["@odata.context"] = "$metadata#" ~ set.name ~ "/$entity";
        odataHeaders(res, i64);
        res.writeJsonBody(entity, 200, res.headers["Content-Type"]);
        return;
      }

      auto p = req.query;
      auto q = parseQuery(p.get("$filter", ""), p.get("$orderby", ""), p.get("$top", ""),
          p.get("$skip", ""), p.get("$count", ""), p.get("$select", ""));
      auto fetched = set.fetch(principal, q, i64);
      size_t total = fetched.total;
      Json[] rows = fetched.rows;
      if (!fetched.complete)
        rows = applyQuery(fetched.rows, q, total);

      if (countOnly) {
        res.headers["OData-Version"] = "4.0";
        res.writeBody(total.to!string, "text/plain");
        return;
      }

      if (q.select.length > 0)
        rows = rows.map!((r) {
          auto j = Json.emptyObject;
          j[set.key] = r[set.key];
          foreach (f; q.select)
            if (r[f].type != Json.Type.undefined)
              j[f] = r[f];
          return j;
        }).array;

      auto body = Json.emptyObject;
      body["@odata.context"] = "$metadata#" ~ set.name;
      if (q.count)
        body["@odata.count"] = i64 ? Json(total.to!string) : Json(total);
      body["value"] = Json(rows);
      odataHeaders(res, i64);
      res.writeJsonBody(body, 200, res.headers["Content-Type"]);
    });
  }

  /// Translate the OData query into a MetricQuery. Returns false if some part
  /// cannot be pushed down (the caller then filters in memory).
  static bool toMetricQuery(const ref ODataQuery q, ref MetricQuery mq) @trusted {
    bool complete = true;
    foreach (f; q.filters) {
      string s = f.value.type == Json.Type.string ? f.value.get!string : "";
      long n = f.value.type == Json.Type.int_ ? f.value.get!long : (s.length > 0 ? safeLong(s) : 0);
      if (f.op == "eq" && f.field == "resourceId")
        mq.resourceId = MonitoredResourceId(s);
      else if (f.op == "eq" && f.field == "name")
        mq.name = s;
      else if (f.field == "timestamp" && (f.op == "ge" || f.op == "gt"))
        mq.fromTime = f.op == "gt" ? n + 1 : n;
      else if (f.field == "timestamp" && (f.op == "le" || f.op == "lt"))
        mq.toTime = f.op == "lt" ? n - 1 : n;
      else
        complete = false;
    }
    if (q.orderBy.length > 0 && q.orderBy != "timestamp")
      complete = false;
    mq.ascending = q.orderBy == "timestamp" && !q.descending;
    mq.offset = q.skip;
    mq.limit = q.top;
    return complete;
  }

  private static long safeLong(string s) {
    try
      return s.to!long;
    catch (Exception)
      return 0;
  }

  private static bool int64AsString(HTTPServerRequest req) {
    return req.headers.get("Accept", "").canFind("IEEE754Compatible=true")
      || req.headers.get("Content-Type", "").canFind("IEEE754Compatible=true");
  }

  private static void odataHeaders(HTTPServerResponse res, bool i64) {
    res.headers["OData-Version"] = "4.0";
    res.headers["Content-Type"] = "application/json;odata.metadata=minimal" ~ (i64 ? ";IEEE754Compatible=true" : "");
  }

  private string buildMetadata() {
    auto x = appender!string;
    x ~= `<?xml version="1.0" encoding="utf-8"?>` ~ "\n";
    x ~= `<edmx:Edmx Version="4.0" xmlns:edmx="http://docs.oasis-open.org/odata/ns/edmx">` ~ "\n";
    x ~= `  <edmx:DataServices>` ~ "\n";
    x ~= `    <Schema Namespace="` ~ schemaNamespace ~ `" xmlns="http://docs.oasis-open.org/odata/ns/edm">` ~ "\n";
    foreach (s; sets) {
      x ~= `      <EntityType Name="` ~ s.typeName ~ `">` ~ "\n";
      x ~= `        <Key><PropertyRef Name="` ~ s.key ~ `"/></Key>` ~ "\n";
      foreach (p; s.properties)
        x ~= `        <Property Name="` ~ p.name ~ `" Type="` ~ p.type ~ `"`
          ~ (p.nullable ? "" : ` Nullable="false"`) ~ "/>\n";
      x ~= "      </EntityType>\n";
    }
    x ~= `      <EntityContainer Name="EntityContainer">` ~ "\n";
    foreach (s; sets)
      x ~= `        <EntitySet Name="` ~ s.name ~ `" EntityType="` ~ schemaNamespace ~ "." ~ s.typeName ~ `"/>` ~ "\n";
    x ~= "      </EntityContainer>\n    </Schema>\n  </edmx:DataServices>\n</edmx:Edmx>\n";
    return x.data;
  }
}

///
unittest {
  auto q = parseQuery("resourceId eq 'r1' and name eq 'cpu.usage' and timestamp ge 100", "timestamp desc", "20", "40", "true", "");
  MetricQuery mq;
  assert(MonitoringODataService.toMetricQuery(q, mq));
  assert(mq.resourceId.value == "r1" && mq.name == "cpu.usage" && mq.fromTime == 100);
  assert(mq.limit == 20 && mq.offset == 40 && !mq.ascending);

  auto other = parseQuery("value gt 5", "", "", "", "", "");
  MetricQuery mq2;
  assert(!MonitoringODataService.toMetricQuery(other, mq2));
}
