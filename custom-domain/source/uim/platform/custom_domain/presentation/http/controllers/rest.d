/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Plain REST/JSON adapter (/api/v1/custom-domain) over the same engine as
/// OData, so both protocols share validation, scopes and error semantics.
///
///   GET    <root>/<resource>[?filter=&orderby=&select=&search=&top=&skip=]  → {items, totalCount}
///   POST   <root>/<resource>                                               → 201 entity
///   GET    <root>/<resource>/:id                                           → entity
///   PUT    <root>/<resource>/:id   (merge, also PATCH)                     → entity
///   DELETE <root>/<resource>/:id                                           → 204
///   GET    <root>/dashboard        (also /statistics)                     → key figures
///   POST   <root>/domains/:id/activate | deactivate
///   POST   <root>/certificates/:id/upload-chain   {"certificatePem": "..."}
///   POST   <root>/certificates/:id/activate       {"domains": ["..."]}
///   POST   <root>/certificates/:id/deactivate
///   POST   <root>/certificates/:id/renew                                   → the successor, with a new key pair
///   POST   <root>/dns-records/:id/check                                    → the record, compared with the DNS
///   GET    <root>/notifications                                            → {items, totalCount} for the caller
///   GET    <root>/search?q=...&top=...                                     → {items, totalCount}, best first
///   GET    <root>/settings, PATCH | PUT (Admin)                            → the settings of the tenant
///   POST   <root>/users/:id/unlock
///   POST   <root>/logs/purge
///   GET    <root>/export?resource=&format=json|yaml|csv                    → a file (Read)
///   POST   <root>/import?resource=&format=json|yaml|csv&overwrite=true     → {created, updated, skipped, problems} (Write)
///   GET    <root>/backup[?scope=service]                                   → a file (Admin)
///   POST   <root>/restore          body: the backup                        → {tenants, records, createdAt} (Admin)
///
/// Administration (Admin): tenants (provider tenant), users, roles, logs (read only).
///
/// Errors: {"error": {"code": "...", "message": "..."}} with the HTTP status.
module uim.platform.custom_domain.presentation.http.controllers.rest;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.stream.operations : readAllUTF8;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Deepest accepted nesting of a request body.
enum size_t maxJsonDepth = 64;

/// Nesting depth of objects and arrays in a JSON text (brackets in strings do not count).
size_t nestingDepth(string text) pure nothrow @nogc {
  size_t depth, deepest;
  bool quoted, escaped;
  foreach (char c; text) {
    if (escaped)
      escaped = false;
    else if (quoted) {
      if (c == '\\')
        escaped = true;
      else if (c == '"')
        quoted = false;
    } else if (c == '"')
      quoted = true;
    else if (c == '{' || c == '[') {
      if (++depth > deepest)
        deepest = depth;
    } else if ((c == '}' || c == ']') && depth > 0)
      depth--;
  }
  return deepest;
}

///
unittest {
  assert(nestingDepth(`{"a":[1,{"b":"[[["}]}`) == 3 && nestingDepth("") == 0);
}

/// REST path segment → entity set.
immutable string[2][] restResources = [
  ["domains", "Domains"], ["keys", "PrivateKeys"], ["certificates", "Certificates"],
  ["tls-configurations", "TlsConfigurations"], ["mappings", "Mappings"],
  ["trusted-certificates", "TrustedCertificates"], ["dns-records", "DnsRecords"],
  ["tenants", "Tenants"], ["users", "Users"], ["roles", "Roles"], ["logs", "LogEntries"]
];

class CustomDomainRestController {
  protected ODataEngine engine;
  protected CustomDomainPorts ports;
  protected SecuritySetup security;
  protected string root;
  protected size_t maxBody;
  protected size_t maxUpload;

  this(ODataEngine engine, CustomDomainPorts ports, SecuritySetup security, string root = "/api/v1/custom-domain",
    size_t maxBody = 4 * 1024 * 1024, size_t maxUpload = 64 * 1024 * 1024) {
    this.engine = engine;
    this.ports = ports;
    this.maxBody = maxBody;
    this.maxUpload = maxUpload;
    this.security = security;
    this.root = "/" ~ root.strip("/");
  }

  void registerRoutes(URLRouter router) {
    router.get(root ~ "/notifications", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => listed(ports.notifications.list(tenantOf(ctx),
          security.callerOf(ctx), currentLanguage).map!(n => notificationRow(n)).array));
    });
    router.get(root ~ "/search", (HTTPServerRequest req, HTTPServerResponse res) {
      size_t top;
      try
        top = req.query.get("top", "0").to!size_t;
      catch (Exception) { // not a number: the default
      }
      handle(req, res, 200, (const RequestContext ctx) => listed(ports.search.search(tenantOf(ctx), req.query.get("q", ""), top,
          security.callerOf(ctx)).map!(h => searchHitRow(h)).array));
    });
    router.post(root ~ "/users/:id/unlock", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.invoke(ctx, "UnlockUser", Json(["id": Json(req.params["id"])])));
    });
    router.post(root ~ "/logs/purge", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.invoke(ctx, "PurgeLogs", Json.emptyObject));
    });
    router.get(root ~ "/export", (HTTPServerRequest req, HTTPServerResponse res) {
      handleFile(req, res, (const RequestContext ctx) => exportFile(ports.exchange, tenantOf(ctx), req.query.get("resource", ""),
          req.query.get("format", ""), security.callerOf(ctx)));
    });
    router.get(root ~ "/backup", (HTTPServerRequest req, HTTPServerResponse res) {
      handleFile(req, res, (const RequestContext ctx) => backupFile(ports.backups, tenantOf(ctx), req.query.get("scope", "") == "service",
          security.callerOf(ctx)));
    });
    router.post(root ~ "/import", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto caller = security.callerOf(ctx);
        caller.require(writeScope); // before the body is read
        auto type = req.headers.get("Content-Type", "").toLower;
        auto sent = type.startsWith("text/csv") ? DataFormat.csv : type.canFind("yaml") ? DataFormat.yaml : DataFormat.json;
        auto format = parseDomainEnumOr(req.query.get("format", ""), sent, "format");
        auto r = ports.exchange.importData(tenantOf(ctx), req.query.get("resource", ""), format,
          bodyText(req, maxUpload, ["application/json", "text/csv", "application/yaml", "text/yaml", "application/x-yaml"]), req.query.get("overwrite", "") == "true", caller);
        return Json([
          "created": Json(r.created), "updated": Json(r.updated), "skipped": Json(r.skipped), "problems": Json(r.problems.map!(p => Json([
              "resource": Json(p.resource), "row": Json(p.row), "message": Json(p.reason.localized(currentLanguage))
            ])).array)
        ]);
      });
    });
    router.post(root ~ "/restore", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto caller = security.callerOf(ctx);
        caller.require(adminScope);
        auto r = ports.backups.restore(tenantOf(ctx), bodyText(req, maxUpload, ["application/json"]), caller);
        return Json(["tenants": Json(r.tenants), "records": Json(r.records), "createdAt": Json(isoTimeText(r.createdAt))]);
      });
    });
    router.get(root ~ "/settings", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.read(ctx, "Settings", ""));
    });
    auto changeSettings = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.update(ctx, "Settings", "", bodyOf(req)));
    };
    router.put(root ~ "/settings", changeSettings);
    router.patch(root ~ "/settings", changeSettings);
    foreach (r; restResources)
      mount(router, r[0], r[1]);

    foreach (path; ["/statistics", "/dashboard"])
      router.get(root ~ path, &statistics);
    router.post(root ~ "/dashboard/refresh", &statistics); // computed with every read
    action(router, "/domains/:id/activate", "ActivateDomain");
    action(router, "/domains/:id/deactivate", "DeactivateDomain");
    action(router, "/certificates/:id/activate", "ActivateCertificate");
    action(router, "/certificates/:id/deactivate", "DeactivateCertificate");
    action(router, "/certificates/:id/renew", "RenewCertificate");
    action(router, "/dns-records/:id/check", "CheckDnsRecord");
    router.post(root ~ "/certificates/:id/upload-chain", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.update(ctx, "Certificates", req.params["id"],
        Json(["certificatePem": Json(textOf(bodyOf(req), "certificatePem"))])));
    });
  }

  protected void statistics(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, 200, (const RequestContext ctx) => engine.read(ctx, "Statistics", ""));
  }

  /// POST path → action with the id of the path (and "domains" of the body).
  protected void action(URLRouter router, string path, string name) {
    router.post(root ~ path, (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto p = Json(["id": Json(req.params["id"])]);
        auto domains = listOf(bodyOf(req), "domains");
        if (domains.length)
          p["domains"] = domains.join(",");
        return engine.invoke(ctx, name, p);
      });
    });
  }

  protected static Json listed(Json[] rows) {
    return Json(["items": Json(rows), "totalCount": Json(rows.length)]);
  }

  protected void mount(URLRouter router, string segment, string set) {
    auto base = root ~ "/" ~ segment;
    auto list = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto page = engine.query(ctx, set, queryOptions(req));
        auto j = Json.emptyObject;
        j["items"] = Json(page.rows);
        j["totalCount"] = page.total;
        if (page.nextSkip > 0)
          j["nextSkip"] = page.nextSkip;
        return j;
      });
    };
    auto create = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 201, (const RequestContext ctx) => engine.create(ctx, set, bodyOf(req)));
    };
    foreach (path; [base, base ~ "/"]) { // clients made by vibe.web.rest end the path with a slash
      router.get(path, list);
      router.post(path, create);
    }
    router.get(base ~ "/:id", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.read(ctx, set, req.params["id"]));
    });
    auto update = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.update(ctx, set, req.params["id"], bodyOf(req)));
    };
    router.put(base ~ "/:id", update);
    router.patch(base ~ "/:id", update);
    router.delete_(base ~ "/:id", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 204, (const RequestContext ctx) {
        engine.remove(ctx, set, req.params["id"]);
        return Json(null);
      });
    });
  }

  /// filter / $filter etc. → OData system query options.
  static string[string] queryOptions(HTTPServerRequest req) @trusted {
    string[string] options;
    foreach (name; ["filter", "orderby", "select", "search", "top", "skip"]) {
      auto value = req.query.get("$" ~ name, req.query.get(name, ""));
      if (value.length > 0)
        options["$" ~ name] = value;
    }
    return options;
  }

  Json bodyOf(HTTPServerRequest req) @trusted {
    return readJsonBody(req, maxBody);
  }

  /// The text of a request body of one of the types. Other types are refused
  /// (415): pages of other sites could send them without being asked.
  static string bodyText(HTTPServerRequest req, size_t maxBytes, const string[] types) @trusted {
    string text;
    try
      text = req.bodyReader.readAllUTF8(false, maxBytes);
    catch (Exception)
      throw new EntitySetException(413, "PayloadTooLarge", "The request body is not UTF-8 or exceeds " ~ maxBytes.to!string ~ " bytes");
    auto type = req.headers.get("Content-Type", "").toLower;
    if (text.length && !types.any!(t => type.startsWith(t)))
      throw new EntitySetException(415, "UnsupportedMediaType", "Content-Type must be " ~ types.join(" or "));
    return text;
  }

  /// The JSON object of a request body ({} if empty). Refuses bodies that are
  /// too large (413) or nested too deeply (the parser is recursive).
  static Json readJsonBody(HTTPServerRequest req, size_t maxBytes) @trusted {
    auto text = bodyText(req, maxBytes, ["application/json"]);
    if (text.strip.length == 0)
      return Json.emptyObject;
    if (nestingDepth(text) > maxJsonDepth)
      throw CustomDomainException.invalid("error.jsonDepth", "JSON", maxJsonDepth.to!string);
    Json j;
    try
      j = parseJsonString(text);
    catch (Exception)
      throw CustomDomainException.invalid("error.requestJson");
    if (!j.isObject)
      throw CustomDomainException.invalid("error.requestObject");
    return j;
  }

  protected void handleFile(HTTPServerRequest req, HTTPServerResponse res, scope DataFile delegate(const RequestContext) @safe make) {
    DataFile file;
    handle(req, res, 200, (const RequestContext ctx) { file = make(ctx); return Json(null); }, () { writeDownload(res, file); });
  }

  /// answer: writes a successful answer other than JSON.
  protected void handle(HTTPServerRequest req, HTTPServerResponse res, int okStatus,
    scope Json delegate(const RequestContext) @safe action, scope void delegate() @safe answer = null) @trusted {
    int status = okStatus;
    Json body;
    try {
      auto ctx = security.resolve(req, "rest");
      if (security.requireAuthentication && !ctx.authenticated) {
        status = 401;
        body = errorBody("Unauthorized", localizedMessage(new Exception("A valid bearer token is required")));
      } else
        body = action(ctx);
    } catch (EntitySetException e) {
      status = e.status;
      body = errorBody(e.code, e.msg);
    } catch (CustomDomainException e) {
      auto t = toEntitySetException(e);
      status = t.status;
      body = errorBody(t.code, t.msg);
    } catch (ODataQueryException e) {
      status = 400;
      body = errorBody("BadRequest", "Invalid query: " ~ e.msg);
    } catch (Exception e) {
      status = 500;
      body = errorBody("InternalError", localizedMessage(new Exception("Internal error")));
      logServiceEvent("error", "unhandled REST error", Json([
            "path": Json(req.requestPath.toString), "error": Json(e.msg)
          ]));
    }
    res.headers["Cache-Control"] = "no-store";
    if (answer !is null && status == okStatus)
      answer();
    else if (status == 204) {
      res.statusCode = 204;
      res.writeVoidBody();
    } else
      res.writeJsonBody(body, status);
  }

  static Json errorBody(string code, string message) {
    auto e = Json.emptyObject;
    e["code"] = code;
    e["message"] = message;
    auto j = Json.emptyObject;
    j["error"] = e;
    return j;
  }
}
