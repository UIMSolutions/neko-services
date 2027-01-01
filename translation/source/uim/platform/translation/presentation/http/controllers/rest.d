/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Plain REST/JSON adapter (/api/v1/translation) over the same engine as
/// OData, so both protocols share validation, scopes and error semantics.
///
///   GET    <root>/<resource>[?<attribute>=<value>&filter=&orderby=&select=&search=&top=&skip=]  → {items, totalCount, count}
///   POST   <root>/<resource>                                               → 201 entity
///   GET    <root>/<resource>/:id                                           → entity
///   PUT    <root>/<resource>/:id   (merge, also PATCH)                     → entity
///   DELETE <root>/<resource>/:id                                           → 204
///   POST   <root>/<resource>/:id/<action>                                  → entity
///            projects: activate, translate {"force": true}, archive, reopen
///            texts:    translate, set-translation {"language", "text"}, review {"language"},
///                      finish-post-editing {"language"}, send-back {"language"}
///            company-mltrs: activate
///            jobs:     process, cancel, retry        users: unlock
///   GET    <root>/company-mltrs/:id/files                                  → {items, totalCount}
///   POST   <root>/company-mltrs/:id/files?name=&description=   body: XLIFF  → 201 {items, totalCount}
///   DELETE <root>/company-mltrs/:id/files/:file                            → 204
///   GET    <root>/resources                                                → paths, attributes and actions
///   GET    <root>/statistics                                               → key figures
///   POST   <root>/translate        {"sourceLanguage", "targetLanguage", "texts": […]}
///   POST   <root>/documents/translate   {"sourceLanguage", "targetLanguage", "content", "contentType"}
///   POST   <root>/documents/translate/async                                → 202, a job (Location)
///   POST   <root>/process-jobs     {"limit": 10}                           → {processed, completed, failed, messages}
///   GET    <root>/notifications                                            → {items, totalCount} for the caller
///   GET    <root>/search?q=...&top=...                                     → {items, totalCount}, best first
///   GET    <root>/settings, PATCH | PUT (Admin)                            → the settings of the tenant
///   POST   <root>/logs/purge
///   GET    <root>/export?resource=&format=json|yaml|csv                    → a file (Read)
///   POST   <root>/import?resource=&format=json|yaml|csv&overwrite=true     → {created, updated, skipped, problems} (Write)
///   GET    <root>/backup[?scope=service]                                   → a file (Admin)
///   POST   <root>/restore          body: the backup                        → {tenants, records, createdAt} (Admin)
///
/// Resources: projects, texts, glossaries, company-mltrs, jobs, languages, domains, text-types, providers.
/// Administration (Admin): tenants (provider tenant), users, roles, logs (read only).
///
/// Errors: {"error": {"code": "...", "message": "..."}} with the HTTP status.
module uim.platform.translation.presentation.http.controllers.rest;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.stream.operations : readAllUTF8;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

class TranslationRestController {
  protected ODataEngine engine;
  protected TranslationPorts ports;
  protected SecuritySetup security;
  protected string root;
  protected size_t maxBody;
  protected size_t maxUpload;

  this(ODataEngine engine, TranslationPorts ports, SecuritySetup security, string root = "/api/v1/translation",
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
    router.get(root ~ "/resources", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => resourceCatalog(engine.model, root));
    });
    router.get(root ~ "/statistics", &statistics);
    router.post(root ~ "/translate", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.invoke(ctx, "TranslateTexts", withAliases(bodyOf(req))));
    });
    router.post(root ~ "/documents/translate", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.invoke(ctx, "TranslateDocument", withAliases(bodyOf(req))));
    });
    router.post(root ~ "/documents/translate/async", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 202, (const RequestContext ctx) {
        auto job = withAliases(bodyOf(req));
        job["jobType"] = "document";
        auto row = engine.create(ctx, "TranslationJobs", job);
        res.headers["Location"] = root ~ "/jobs/" ~ row["id"].get!string;
        return row;
      });
    });
    router.post(root ~ "/process-jobs", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => engine.invoke(ctx, "ProcessJobs", bodyOf(req)));
    });
    mltrFiles(router);
    foreach (r; resourceInfos) {
      foreach (a; r.actions)
        action(router, r.path ~ "/:id/" ~ a.name, a.odataAction);
      mount(router, r.path, r.entitySet);
    }
  }

  protected void mltrFiles(URLRouter router) {
    auto path = root ~ "/company-mltrs/:id/files";
    router.get(path, (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) => listed(ports.mltrs.files(tenantOf(ctx), CompanyMltrId(req.params["id"]),
          security.callerOf(ctx)).map!(f => mltrFileRow(f)).array));
    });
    router.post(path, (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 201, (const RequestContext ctx) {
        auto caller = security.callerOf(ctx);
        caller.require(writeScope); // before the body is read
        auto text = bodyText(req, maxUpload, ["application/x-xliff+xml", "application/xliff+xml", "application/xml", "text/xml"]);
        return listed(ports.mltrs.addFile(tenantOf(ctx), CompanyMltrId(req.params["id"]), req.query.get("name", ""),
          req.query.get("description", ""), text, caller).map!(f => mltrFileRow(f)).array);
      });
    });
    router.delete_(path ~ "/:file", (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 204, (const RequestContext ctx) {
        ports.mltrs.removeFile(tenantOf(ctx), CompanyMltrId(req.params["id"]), MltrFileId(req.params["file"]), security.callerOf(ctx));
        return Json(null);
      });
    });
  }

  /// Without the units.
  protected static Json mltrFileRow(const MltrFile f) {
    return Json([
      "id": Json(f.id.value), "name": Json(f.name), "description": Json(f.description), "sourceLanguage": Json(f.sourceLanguage),
      "targetLanguage": Json(f.targetLanguage), "domainName": Json(f.domainName), "objectName": Json(f.objectName),
      "unitCount": Json(cast(long) f.units.length), "createdAt": isoTime(f.createdAt), "createdBy": Json(f.createdBy.value)
    ]);
  }

  /// "text" for one text, and "domain" for "domainName".
  protected static Json withAliases(Json p) @trusted {
    auto j = Json.emptyObject;
    foreach (string name, v; p)
      j[name == "domain" ? "domainName" : name] = v;
    if ("text" in j && "texts" !in j) {
      j["texts"] = Json([j["text"]]);
      j.remove("text");
    }
    return j;
  }

  protected void statistics(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, 200, (const RequestContext ctx) => engine.read(ctx, "Statistics", ""));
  }

  /// POST path → action with the id of the path and the parameters of the body.
  protected void action(URLRouter router, string path, string name) {
    router.post(root ~ "/" ~ path, (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto p = bodyOf(req);
        p["id"] = req.params["id"];
        return engine.invoke(ctx, name, p);
      });
    });
  }

  protected static Json listed(Json[] rows) {
    return Json(["items": Json(rows), "totalCount": Json(rows.length), "count": Json(rows.length)]);
  }

  protected void mount(URLRouter router, string segment, string set) {
    auto base = root ~ "/" ~ segment;
    auto list = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 200, (const RequestContext ctx) {
        auto page = engine.query(ctx, set, queryOptions(req, engine.model.find(set)));
        auto j = Json.emptyObject;
        j["items"] = Json(page.rows);
        j["totalCount"] = page.total;
        j["count"] = page.rows.length; // of this page
        if (page.nextSkip > 0)
          j["nextSkip"] = page.nextSkip;
        return j;
      });
    };
    auto create = (HTTPServerRequest req, HTTPServerResponse res) {
      handle(req, res, 201, (const RequestContext ctx) {
        auto row = engine.create(ctx, set, bodyOf(req));
        res.headers["Location"] = base ~ "/" ~ row["id"].get!string;
        return row;
      });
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

  /// filter or $filter etc. → system query options; other names are conditions.
  static string[string] queryOptions(HTTPServerRequest req, const ODataEntitySetDef set) @trusted {
    string[string] options, conditions;
    foreach (name, value; req.query.byKeyValue) {
      auto option = name.startsWith("$") ? name[1 .. $] : name;
      if (["filter", "orderby", "select", "search", "top", "skip"].canFind(option)) {
        if (value.length)
          options["$" ~ option] = value;
      } else if (!name.startsWith("$"))
        conditions[name] = value;
    }
    auto filter = filterOf(set, conditions);
    if (filter.length)
      options["$filter"] = "$filter" in options ? "(" ~ options["$filter"] ~ ") and " ~ filter : filter;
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
    requireJsonDepth(text);
    Json j;
    try
      j = parseJsonString(text);
    catch (Exception)
      throw TranslationException.invalid("error.requestJson");
    if (!j.isObject)
      throw TranslationException.invalid("error.requestObject");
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
    } catch (TranslationException e) {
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
