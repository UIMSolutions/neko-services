/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The API "Software Translation" of the SAP Translation Hub, below /translationhub/api/v2:
///
///   GET    /languages | /domains[?onlyGroups=true] | /texttypes   [?search=]
///   POST   /translate                                texts of a user interface, repositories first
///   GET | POST             /fileProjects
///   GET | PUT | DELETE     /fileProjects/:id
///   POST   /fileProjects/:id/files                   multipart: file, filePath, pathToGenerateTranslations
///   GET    /fileProjects/:id/files
///   DELETE /fileProjects/:id/files/:file
///   POST | GET /fileProjects/:id[/files/:file]/executions      {"operation": "PULL_TRANSLATE"}
///   GET | DELETE /fileProjects/:id/executions/:execution
///   GET    /fileProjects/:id[/files/:file]/translations?language=de,fr
///   GET    /fileProjects/:id/files/content | /fileProjects/:id/files/:file/content   a ZIP archive
///
/// Errors: {"error": {"code": 1008, "message": "…"}}; code: that of SAP if there is one, else the HTTP status.
/// Projects of Git repositories and ABAP systems are not offered: they need a connection to those systems.
module uim.platform.translation.presentation.http.controllers.software;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Codes of SAP by the key of our message; "term" for what was not found.
private immutable string[2][] sapCodes = [
  ["@term.project", "1008"], ["rule.noFiles", "1011"], ["rule.notTranslated", "1012"], ["rule.notFileProject", "1013"],
  ["rule.projectOpenJobs", "1114"], ["@term.file", "1116"], ["error.filePath", "1125"], ["error.fileFormat", "1127"]
];

private immutable string[string] projectMembers;
shared static this() {
  projectMembers = [
    "id": "", "name": "text", "sourceLanguage": "text", "targetLanguages": "texts", "domain": "text", "isReviewMandatory": "bool",
    "isPostEditingMandatory": "bool", "companyMltrId": "id", "companyMLTRId": "id", "escapeNonAscii": "bool", "fileType": "text",
    "createdByUserId": "", "createdByUserName": ""
  ];
}

class SoftwareTranslationController : SapController {
  this(TranslationPorts ports, SecuritySetup security, size_t maxBody) {
    super(ports, security, maxBody);
  }

  void registerRoutes(URLRouter router) {
    enum root = softwareApiRoot;
    enum project = root ~ "/fileProjects/:id";
    router.get(root ~ "/languages", &languages);
    router.get(root ~ "/domains", &domains);
    router.get(root ~ "/texttypes", &textTypes);
    router.post(root ~ "/translate", &translate);
    router.get(root ~ "/fileProjects", &projects);
    router.post(root ~ "/fileProjects", &createProject);
    router.get(project, &project_);
    router.put(project, &changeProject);
    router.delete_(project, &removeProject);
    router.get(project ~ "/files", &files);
    router.post(project ~ "/files", &upload);
    router.get(project ~ "/files/content", &content); // before the pattern :file
    router.delete_(project ~ "/files/:file", &removeFile);
    router.get(project ~ "/files/:file/content", &content);
    foreach (owner; [project, project ~ "/files/:file"]) {
      router.get(owner ~ "/translations", &translations);
      router.post(owner ~ "/executions", &execute);
      router.get(owner ~ "/executions", &executions);
      router.get(owner ~ "/executions/:execution", &execution);
      router.delete_(owner ~ "/executions/:execution", &cancel);
    }
  }

  protected override Json failureBody(ref SapFailure f) {
    long code = f.status;
    if (f.reason !is null) {
      auto key = f.reason.key == "error.notFound" && f.reason.args.length ? f.reason.args[0] : f.reason.key;
      foreach (c; sapCodes)
        if (c[0] == key)
          code = c[1].to!long;
      if (key.startsWith("Unknown property"))
        code = 1123;
      else if (key == "error.importValue" && f.reason.args[0] == "operation")
        code = 99;
    }
    return Json(["error": Json(["code": Json(code), "message": Json(f.message)])]);
  }

  // ── reference data ────────────────────────────────────────────────────

  /// rows with an id or name that contains ?search=
  private void reference(HTTPServerRequest req, HTTPServerResponse res, string name, Json[] rows) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(readScope);
      auto search = req.query.get("search", "").toLower;
      res.writeJsonBody(Json([name: Json(rows.filter!(r => textOf(r, "id").toLower.canFind(search)
          || textOf(r, "name").toLower.canFind(search)).array)]));
    });
  }

  void languages(HTTPServerRequest req, HTTPServerResponse res) {
    reference(req, res, "languages", translationLanguages.map!(l => Json([
        "id": Json(l.id), "name": Json(l.name), "bcpcode": Json(regionalCode(l.id))
      ])).array);
  }

  void domains(HTTPServerRequest req, HTTPServerResponse res) {
    Json row(string id, string name) {
      return Json(["id": Json(id), "name": Json(name)]);
    }

    auto rows = domainGroups.map!(g => row(g.id, g.name)).array;
    if (req.query.get("onlyGroups", "") != "true")
      rows ~= translationDomains.map!(d => row(d.id, d.name)).array;
    reference(req, res, "domains", rows);
  }

  void textTypes(HTTPServerRequest req, HTTPServerResponse res) {
    reference(req, res, "texttypes", sapTextTypes.map!(t => Json(["id": Json(t.id), "name": Json(t.name)])).array);
  }

  // ── translate ─────────────────────────────────────────────────────────

  void translate(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      auto p = bodyOf(req);
      requireMembers(p, [
          "sourceLanguage": "text", "targetLanguages": "texts", "enableMT": "bool", "minQuality": "number", "statsOnly": "bool",
          "StatsOnly": "bool", "domain": "text", "companyMltrId": "id", "companyMLTRId": "id", "units": "list"
        ], false);
      SoftwareRequest r;
      r.tenantId = tenantOf(ctx);
      r.caller = caller;
      if (textOf(p, "sourceLanguage").length)
        r.sourceLanguage = textOf(p, "sourceLanguage");
      r.targetLanguages = textsOf(p, "targetLanguages");
      r.domainName = textOf(p, "domain");
      r.companyMltrId = mltrOf(p);
      r.enableMachine = boolOf(p, "enableMT", true);
      r.minQuality = cast(int) longOf(p, "minQuality").clamp(-1, 101);
      r.statsOnly = boolOf(p, "statsOnly") || boolOf(p, "StatsOnly");
      r.units = unitsOf(p);
      res.writeJsonBody(Json(["units": Json(ports.software.translate(r).map!(u => unitJson(u, r.statsOnly)).array)]));
    });
  }

  private static string mltrOf(Json p) {
    auto id = idOf(p, "companyMltrId");
    return id.length ? id : idOf(p, "companyMLTRId");
  }

  private static SoftwareUnit[] unitsOf(Json p) @trusted {
    SoftwareUnit[] units;
    if ("units" in p && p["units"].type == Json.Type.array)
      foreach (u; p["units"]) {
        requireMembers(u, ["key": "text", "value": "text", "textType": "text", "maxLength": "number", "searchData": "object"], false);
        auto unit = SoftwareUnit(textOf(u, "key"), textOf(u, "value"), textOf(u, "textType"), longOf(u, "maxLength"));
        if ("searchData" in u && u["searchData"].isObject) {
          unit.searchLanguage = textOf(u["searchData"], "language");
          unit.searchValue = textOf(u["searchData"], "value");
        }
        units ~= unit;
      }
    return units;
  }

  private static Json unitJson(const UnitResult u, bool statsOnly) {
    Json[] found;
    foreach (x; u.translations) {
      auto j = Json(["language": Json(x.language), "translationProvider": Json(cast(int) x.source), "qualityIndex": Json(x.qualityIndex)]);
      if (!statsOnly)
        j["value"] = x.value;
      found ~= j;
    }
    return Json([
      "textType": Json(u.unit.textType), "domain": Json(u.domainName), "key": Json(u.unit.key), "value": Json(u.unit.value),
      "translations": Json(found)
    ]);
  }

  // ── projects ──────────────────────────────────────────────────────────

  /// The project of the path; only those with files exist here.
  private TranslationProject projectOf(HTTPServerRequest req, const RequestContext ctx, const Caller caller) {
    auto p = ports.projects.get(tenantOf(ctx), TranslationProjectId(req.params["id"]), caller);
    if (p.projectType != ProjectType.file)
      throw TranslationException.ruleViolation("rule.notFileProject", p.name);
    return p;
  }

  private static Json projectJson(const TranslationProject p) {
    return Json([
      "id": sapId(p.id.value), "name": Json(p.name), "sourceLanguage": Json(p.sourceLanguage),
      "targetLanguages": Json(p.targetLanguages.map!(l => Json(l)).array), "domain": Json(p.domainName),
      "isReviewMandatory": Json(p.reviewRequired), "isPostEditingMandatory": Json(p.postEditingRequired),
      "companyMltrId": p.companyMltrId.length ? sapId(p.companyMltrId) : Json(null), "createdByUserId": Json(p.createdBy.value),
      "createdByUserName": Json(p.createdBy.value), "escapeNonAscii": Json(p.escapeNonAscii),
      "fileType": p.fileType.length ? Json(p.fileType.toUpper) : Json(null)
    ]);
  }

  private static Changes!ProjectInput inputOf(Json p) {
    requireMembers(p, projectMembers, true);
    Changes!ProjectInput c;
    void text(string name)(string key) {
      if (key in p) {
        __traits(getMember, c.values, name) = textOf(p, key);
        c.set(name);
      }
    }

    void flag(string name)(string key) {
      if (key in p) {
        __traits(getMember, c.values, name) = boolOf(p, key);
        c.set(name);
      }
    }

    text!"name"("name");
    text!"sourceLanguage"("sourceLanguage");
    text!"domainName"("domain");
    flag!"reviewRequired"("isReviewMandatory");
    flag!"postEditingRequired"("isPostEditingMandatory");
    flag!"escapeNonAscii"("escapeNonAscii");
    if ("targetLanguages" in p) {
      c.values.targetLanguages = textsOf(p, "targetLanguages");
      c.set("targetLanguages");
    }
    if ("companyMltrId" in p || "companyMLTRId" in p) {
      c.values.companyMltrId = mltrOf(p);
      c.set("companyMltrId");
    }
    return c;
  }

  /// "PROPERTIES" → "properties"
  private static string fileTypeOf(Json p) {
    auto name = textOf(p, "fileType");
    foreach (known; domainEnumValues!FileType)
      if (known.toUpper == name.toUpper)
        return known;
    return name; // refused by the use case
  }

  void projects(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      res.writeJsonBody(Json(ports.projects.list(tenantOf(ctx), caller).filter!(p => p.projectType == ProjectType.file)
        .map!(p => projectJson(p)).array));
    });
  }

  void project_(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) { res.writeJsonBody(projectJson(projectOf(req, ctx, caller))); });
  }

  void createProject(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(writeScope);
      auto p = bodyOf(req);
      auto input = inputOf(p);
      input.values.projectType = "file";
      input.values.fileType = fileTypeOf(p);
      input.set("projectType").set("fileType");
      auto t = tenantOf(ctx);
      auto created = ports.projects.create(CreateCommand!ProjectInput(t, caller, ports.projects.nextNumber(t, caller), input));
      res.headers["Location"] = softwareApiRoot ~ "/fileProjects/" ~ created.id.value;
      res.writeJsonBody(projectJson(created), 201);
    });
  }

  void changeProject(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(writeScope);
      auto stored = projectOf(req, ctx, caller);
      auto p = bodyOf(req);
      auto input = inputOf(p);
      if (textOf(p, "fileType").length && fileTypeOf(p) != stored.fileType)
        throw TranslationException.conflict("error.immutable", "fileType", stored.name);
      res.writeJsonBody(projectJson(ports.projects.update(UpdateCommand!ProjectInput(tenantOf(ctx), caller, stored.id.value, input))));
    });
  }

  void removeProject(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      ports.projects.remove(tenantOf(ctx), projectOf(req, ctx, caller).id, caller);
      answerEmpty(res);
    });
  }

  private static void answerEmpty(HTTPServerResponse res) {
    res.statusCode = 204;
    res.writeVoidBody();
  }

  // ── files ─────────────────────────────────────────────────────────────

  private static Json fileJson(const ProjectFile f) {
    return Json([
      "id": sapId(f.id.value), "pathToFile": Json(f.name), "pathToGenerateTranslations": orNull(f.targetPattern),
      "uploadedAt": isoTime(f.updatedAt), "uploadedByUserId": Json(f.updatedBy.value)
    ]);
  }

  /// The file of the path; null: all files.
  private static ProjectFileId fileOf(HTTPServerRequest req) {
    return ProjectFileId(req.params.get("file", ""));
  }

  void files(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      res.writeJsonBody(Json(ports.files.list(tenantOf(ctx), projectOf(req, ctx, caller).id, caller).map!(f => fileJson(f)).array));
    });
  }

  void upload(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) @trusted {
      caller.require(writeScope);
      auto project = projectOf(req, ctx, caller);
      auto f = uploadedFile(req);
      UploadFile u = {tenantId: tenantOf(ctx), caller: caller, projectId: project.id.value};
      auto folder = req.form.get("filePath", "").strip.strip("/");
      u.name = (folder.length ? folder ~ "/" : "") ~ f.name;
      u.targetPattern = req.form.get("pathToGenerateTranslations", "");
      u.data = f.data;
      res.writeJsonBody(fileJson(ports.files.upload(u)), 201);
    });
  }

  void removeFile(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      ports.files.remove(tenantOf(ctx), projectOf(req, ctx, caller).id, fileOf(req), caller);
      answerEmpty(res);
    });
  }

  void content(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      auto project = projectOf(req, ctx, caller);
      writeDownload(res, translationsZip(ports.files, project, fileOf(req), languagesOf(req), caller));
    });
  }

  /// ?language=de,fr
  private static string[] languagesOf(HTTPServerRequest req) {
    return req.query.get("language", "").splitter(',').map!(l => languageOfSapCode(l.strip.idup)).filter!(l => l.length > 0).array;
  }

  // ── executions ────────────────────────────────────────────────────────

  private static Json executionJson(const TranslationJob j) {
    string status = j.status == JobStatus.pending ? "CREATED" : j.status == JobStatus.processing ? "EXECUTING" : "COMPLETED";
    Json[] log;
    void entry(string type, long at, string code, string message) {
      if (at > 0)
        log ~= Json(["type": Json(type), "createdAt": isoTime(at), "code": Json(code), "message": Json(message)]);
    }

    entry("INFO", j.createdAt, "execution-queued", "Execution was queued");
    entry("INFO", j.startedAt, "translation-started", "Translation started");
    if (j.status == JobStatus.failed)
      entry("ERROR", j.completedAt, "translation-failed", j.statusMessage);
    else if (j.status == JobStatus.cancelled)
      entry("INFO", j.updatedAt, "cancelled", "Execution was cancelled");
    else
      entry("INFO", j.completedAt, "completed", "Translation finished");
    return Json([
      "id": sapId(j.id.value), "projectId": sapId(j.projectId.value), "operation": Json("PULL_TRANSLATE"), "status": Json(status),
      "percentDone": Json(j.isOpen ? 0 : 100), "createdBy": Json(j.createdBy.value),
      "fileId": j.fileId.isNull ? Json(null) : sapId(j.fileId.value), "createdAt": isoTime(j.createdAt), "finishedAt": isoTime(j.completedAt),
      "cancelled": Json(j.status == JobStatus.cancelled), "errors": Json(j.status == JobStatus.failed), "warnings": Json(null),
      "log": Json(log), "childExecutions": Json(null)
    ]);
  }

  /// The executions of the project or of the file of the path, newest first.
  private TranslationJob[] jobsOf(HTTPServerRequest req, const RequestContext ctx, const Caller caller) {
    auto project = projectOf(req, ctx, caller);
    auto file = fileOf(req);
    return ports.jobs.list(tenantOf(ctx), caller).filter!(j => j.projectId == project.id && (file.isNull || j.fileId == file)).array
      .sort!((a, b) => a.createdAt > b.createdAt).array;
  }

  private TranslationJob jobOf(HTTPServerRequest req, const RequestContext ctx, const Caller caller) {
    auto id = req.params["execution"];
    auto found = jobsOf(req, ctx, caller).find!(j => j.id.value == id);
    if (found.length == 0)
      throw TranslationException.notFound("job", id);
    return found[0];
  }

  void execute(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(writeScope);
      auto project = projectOf(req, ctx, caller);
      auto p = bodyOf(req);
      requireMembers(p, ["operation": "text"], true);
      if (textOf(p, "operation") != "PULL_TRANSLATE") // there is no system to push to
        throw TranslationException.invalid("error.importValue", "operation", textOf(p, "operation"));
      res.writeJsonBody(executionJson(ports.files.execute(tenantOf(ctx), project.id, fileOf(req), caller)), 201);
    });
  }

  void executions(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      res.writeJsonBody(Json(jobsOf(req, ctx, caller).map!(j => executionJson(j)).array));
    });
  }

  void execution(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) { res.writeJsonBody(executionJson(jobOf(req, ctx, caller))); });
  }

  void cancel(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      ports.jobs.cancel(tenantOf(ctx), jobOf(req, ctx, caller).id, caller);
      answerEmpty(res);
    });
  }

  // ── translations ──────────────────────────────────────────────────────

  void translations(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      auto project = projectOf(req, ctx, caller);
      auto file = fileOf(req);
      auto files = ports.files.list(tenantOf(ctx), project.id, caller);
      if (!file.isNull && !files.any!(f => f.id == file))
        throw TranslationException.notFound("file", file.value);
      if (files.length == 0)
        throw TranslationException.conflict("rule.noFiles", project.name);
      auto wanted = languagesOf(req);
      foreach (l; wanted)
        project.requireTarget(l);
      Json[] rows;
      long sequence;
      foreach (text; ports.texts.byProject(tenantOf(ctx), project.id, caller)) {
        if (!file.isNull && text.fileId != file)
          continue;
        sequence++;
        foreach (x; text.translations)
          if (wanted.length ? wanted.canFind(x.language) : project.targetLanguages.canFind(x.language))
            rows ~= translationJson(project, text, x, sequence);
      }
      if (rows.length == 0)
        throw TranslationException.conflict("rule.notTranslated", project.name);
      res.writeJsonBody(Json(rows));
    });
  }

  private static Json translationJson(const TranslationProject project, const ProjectText text, const TextTranslation x, long sequence) {
    string status;
    final switch (translationStateOf(project, x)) {
    case TranslationState.untranslated:
      status = "UNTRANSLATED";
      break;
    case TranslationState.translated:
      status = "TRANSLATED";
      break;
    case TranslationState.inPostEditing:
      status = "IN_POST_EDITING";
      break;
    case TranslationState.inReview:
      status = "IN_REVIEW";
      break;
    case TranslationState.reviewed:
      status = "REVIEWED";
      break;
    }
    auto repository = x.provider == TranslationProvider.companyMltr || x.provider == TranslationProvider.mltr;
    return Json([
      "key": Json(text.id.value), "displayedKey": Json(text.name), "value": Json(x.text), "sourceValue": Json(text.sourceText),
      "textType": Json(text.textTypeCode), "dataType": Json("PLAINTEXT"), "contextNote": orNull(text.context),
      "sourceLanguage": Json(project.sourceLanguage), "targetLanguage": Json(x.language),
      "maxWidth": text.maxLength > 0 ? Json(text.maxLength) : Json(null), "changedBy": Json(text.updatedBy.value),
      "changedAt": isoTime(x.translatedAt), "source": Json(repository ? "MLTR" : "MT"), "sequence": Json(sequence),
      "status": Json(status), "fileId": sapId(text.fileId.value), "qIndex": Json(x.qualityScore)
    ]);
  }
}
