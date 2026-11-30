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
/// Entity sets: LogEntries, Traces, Alerts, AlertRules, LogStreams, Pipelines,
/// Dashboards, NotificationChannels, RetentionPolicies. Changes go through the
/// REST API (/api/v1).
module neko.services.logging.presentation.odata.service;

import std.algorithm : canFind, map;
import std.array : appender, array;
import std.conv : to;
import std.string : indexOf, startsWith, endsWith;
import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import vibe.textfilter.urlencode : urlDecode;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports.usecases;
import neko.services.logging.presentation.http.support;
import neko.services.logging.presentation.http.security;
import neko.services.logging.presentation.odata.model;
import neko.services.logging.presentation.odata.query;

@safe:

enum schemaNamespace = "neko.services.logging";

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

class LoggingODataService {
  private EntitySet[] sets;
  private RequestAuthenticator auth;
  private string basePath;
  private string metadataXml;

  this(RequestAuthenticator auth, string basePath, ILogSearchUseCase search, ITraceUseCase traces,
      IAlertUseCase alerts, IResourceUseCase!AlertRule rules, IResourceUseCase!LogStream streams,
      IResourceUseCase!Pipeline pipelines, IResourceUseCase!Dashboard dashboards,
      IResourceUseCase!NotificationChannel channels, IResourceUseCase!RetentionPolicy policies) {
    this.auth = auth;
    this.basePath = basePath;

    // LogEntries: $filter / $orderby=timestamp are pushed down to the log store
    auto logProps = edmProperties!LogEntry("id");
    sets ~= EntitySet("LogEntries", "LogEntry", "id", logProps,
      (const Principal p, const ref ODataQuery q, bool i64) {
        LogQuery lq;
        bool complete = toLogQuery(q, lq);
        if (!complete) {
          lq.offset = 0;
          lq.limit = 10_000;
        }
        auto page = search.search(p, lq);
        return FetchResult(page.items.map!(e => toEntity(e, logProps, i64)).array, page.total, complete);
      },
      (const Principal p, string key, bool i64) => toEntity(search.get(p, key), logProps, i64));

    auto traceProps = edmProperties!TraceSummary("traceId");
    sets ~= EntitySet("Traces", "Trace", "traceId", traceProps,
      (const Principal p, const ref ODataQuery q, bool i64) =>
        FetchResult(traces.recentTraces(p, 500).map!(t => toEntity(t, traceProps, i64)).array),
      (const Principal p, string key, bool i64) {
        foreach (t; traces.recentTraces(p, 500))
          if (t.traceId == key)
            return toEntity(t, traceProps, i64);
        throw new NotFoundException("Trace", key);
      });

    auto alertProps = edmProperties!Alert("id");
    sets ~= EntitySet("Alerts", "Alert", "id", alertProps,
      (const Principal p, const ref ODataQuery q, bool i64) =>
        FetchResult(alerts.list(p, "").map!(a => toEntity(a, alertProps, i64)).array),
      (const Principal p, string key, bool i64) => toEntity(alerts.get(p, key), alertProps, i64));

    sets ~= resourceSet!AlertRule("AlertRules", "AlertRule", rules);
    sets ~= resourceSet!LogStream("LogStreams", "LogStream", streams);
    sets ~= resourceSet!Pipeline("Pipelines", "Pipeline", pipelines);
    sets ~= resourceSet!Dashboard("Dashboards", "Dashboard", dashboards);
    sets ~= resourceSet!NotificationChannel("NotificationChannels", "NotificationChannel", channels);
    sets ~= resourceSet!RetentionPolicy("RetentionPolicies", "RetentionPolicy", policies);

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

  /// Translate the OData query into a LogQuery. Returns false if some part
  /// cannot be pushed down (the caller then filters in memory).
  static bool toLogQuery(const ref ODataQuery q, ref LogQuery lq) @trusted {
    bool complete = true;
    foreach (f; q.filters) {
      string s = f.value.type == Json.Type.string ? f.value.get!string : "";
      long n = f.value.type == Json.Type.int_ ? f.value.get!long : (s.length > 0 ? safeLong(s) : 0);
      if (f.func == "contains" && f.field == "message")
        lq.text = s;
      else if (f.op == "eq" && f.field == "level")
        lq.exactLevel = s;
      else if (f.op == "eq" && f.field == "streamId")
        lq.streamId = LogStreamId(s);
      else if (f.op == "eq" && f.field == "traceId")
        lq.traceId = TraceId(s);
      else if (f.op == "eq" && f.field == "correlationId")
        lq.correlationId = s;
      else if (f.op == "eq" && f.field == "source")
        lq.source = s;
      else if (f.op == "eq" && f.field == "componentName")
        lq.componentName = s;
      else if (f.field == "timestamp" && (f.op == "ge" || f.op == "gt"))
        lq.fromTime = f.op == "gt" ? n + 1 : n;
      else if (f.field == "timestamp" && (f.op == "le" || f.op == "lt"))
        lq.toTime = f.op == "lt" ? n - 1 : n;
      else
        complete = false;
    }
    if (q.orderBy.length > 0 && q.orderBy != "timestamp")
      complete = false;
    lq.ascending = q.orderBy == "timestamp" && !q.descending;
    lq.offset = q.skip;
    lq.limit = q.top;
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
  auto q = parseQuery("level eq 'error' and contains(message,'disk') and timestamp ge 100", "timestamp desc", "20", "40", "true", "");
  LogQuery lq;
  assert(LoggingODataService.toLogQuery(q, lq));
  assert(lq.exactLevel == "error" && lq.text == "disk" && lq.fromTime == 100);
  assert(lq.limit == 20 && lq.offset == 40 && !lq.ascending);

  auto other = parseQuery("tags eq 'x'", "", "", "", "", "");
  LogQuery lq2;
  assert(!LoggingODataService.toLogQuery(other, lq2));
}
