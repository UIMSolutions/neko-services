/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The API "Document Translation" of the SAP Translation Hub, below /document-translation/api/v1:
///
///   POST   /translation                  the translated document at once
///   POST   /translation/jobs             202, translated in the background
///   GET    /translation/jobs             $top, $skip, $count; the jobs of the caller
///   GET    /translation/jobs/:id         303 to the result if it is ready (enableRedirect=false: 200)
///   GET    /translation/jobs/:id/result
///   DELETE /translation/jobs/:id
///   GET    /translation/jobs/storageconsumption
///   GET    /languages
///
/// A document is the part "file" of multipart/form-data, the body itself, or JSON {"contentType", "encoding":
/// "plain" | "base64", "data", "sourceLanguage", "targetLanguage"}. Parameters of the URL win over the JSON.
/// Without a source language it is recognized. The answer is the document, or JSON if Accept asks for it.
/// Documents and translations are deleted after three days.
///
/// Errors: {"error": {"code": "ResourceNotFound", "status": 404, "message", "target", "requestId"}}
module uim.platform.translation.presentation.http.controllers.documents;

import std.base64 : Base64;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.stream.operations : readAll;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Most characters of a document that is translated at once; scripts without an alphabet need more time.
long immediateLimit(string sourceLanguage) {
  switch (primaryLanguage(sourceLanguage)) {
  case "ja":
    return 13_500;
  case "zh":
    return 14_500;
  case "ko":
    return 12_500;
  case "th":
    return 7000;
  default:
    return 40_000;
  }
}

/// Most bytes of the documents that one user keeps.
enum long documentQuota = 600L * 1024 * 1024;

class DocumentTranslationController : SapController {
  private struct Document {
    string content;
    string contentType;
    string encoding; /// "" or "base64"
    string fileName;
    string source;
    string target;
    bool json; /// sent as JSON
  }

  this(TranslationPorts ports, SecuritySetup security, size_t maxBody) {
    super(ports, security, maxBody);
  }

  void registerRoutes(URLRouter router) {
    enum translation = documentApiRoot ~ "/translation";
    enum jobs = translation ~ "/jobs";
    foreach (slash; ["", "/"]) {
      router.post(translation ~ slash, &translate);
      router.post(jobs ~ slash, &createJob);
      router.get(jobs ~ slash, &list);
      router.get(documentApiRoot ~ "/languages" ~ slash, &languages);
    }
    router.get(jobs ~ "/storageconsumption", &consumption); // before the pattern :id
    router.get(jobs ~ "/:id", &show);
    router.delete_(jobs ~ "/:id", &remove);
    router.get(jobs ~ "/:id/result", &result);
  }

  protected override Json failureBody(ref SapFailure f) {
    string target;
    if (f.reason !is null)
      switch (f.reason.key) {
      case "error.tooLong":
        f.status = 413;
        f.code = "CodePointCountLimitExceeded";
        target = "data";
        break;
      case "error.documentType", "error.fileFormat", "error.markup", "error.documentJson", "error.xliffFormat":
        f.status = 415;
        f.code = "UnsupportedInputFormat";
        target = "data";
        break;
      case "error.language", "error.sameLanguage":
        f.code = "UnsupportedLanguagePair";
        target = "targetLanguage";
        break;
      case "error.detection":
        f.code = "LanguageDetectionError";
        target = "sourceLanguage";
        break;
      case "error.requestJson", "error.requestObject", "error.jsonDepth":
        f.code = "JsonParseError";
        break;
      case "error.notFound":
        f.code = "ResourceNotFound";
        break;
      case "rule.providerUnavailable":
        f.code = "TranslationEngineUnavailable";
        break;
      default:
        if (f.reason.kind == TranslationErrorKind.invalid)
          f.code = "DataValidationError";
      }
    return sapError(f.code, f.status, f.message, target);
  }

  private static Json sapError(string code, int status, string message, string target = "") {
    return Json(["error": Json([
        "code": Json(code), "status": Json(status), "message": Json(message), "target": Json(target), "requestId": Json(randomToken(16))
      ])]);
  }

  // ── reading and writing documents ─────────────────────────────────────

  /// Binary documents are base64 inside of the service.
  private static void setContent(ref Document d, immutable(ubyte)[] data) @trusted {
    d.encoding = documentFormatOf(d.contentType) == DocumentFormat.office ? "base64" : "";
    if (d.encoding.length)
      d.content = Base64.encode(data).idup;
    else {
      import std.utf : validate;

      d.content = cast(string) data;
      try
        validate(d.content);
      catch (Exception)
        throw TranslationException.invalid("error.fileFormat", "UTF-8");
      d.content = d.content.chompPrefix("\uFEFF");
    }
  }

  private Document documentOf(HTTPServerRequest req) @trusted {
    Document d;
    auto type = req.headers.get("Content-Type", "");
    auto plain = plainMediaType(type);
    auto query = req.query;
    if (plain == "multipart/form-data") {
      auto f = uploadedFile(req);
      d.fileName = f.name;
      // programs often send a general type, then the name tells more
      auto known = mediaTypeOfFile(f.name);
      d.contentType = known.length ? known : f.contentType;
      setContent(d, f.data);
    } else if (plain == "application/json" && !query.get("contentType", "").length) {
      d.json = true;
      auto p = bodyOf(req);
      requireMembers(p, [
          "sourceLanguage": "text", "targetLanguage": "text", "contentType": "text", "encoding": "text", "data": "text",
          "strictMode": "bool"
        ], true);
      d.source = textOf(p, "sourceLanguage");
      d.target = textOf(p, "targetLanguage");
      d.contentType = textOf(p, "contentType");
      auto encoding = textOf(p, "encoding");
      if (!["", "plain", "base64"].canFind(encoding))
        throw TranslationException.invalid("error.invalidValue", "encoding", encoding, "plain, base64");
      d.encoding = encoding == "base64" ? encoding : "";
      d.content = textOf(p, "data");
    } else {
      d.contentType = type;
      ubyte[] data;
      try
        data = req.bodyReader.readAll(maxBody);
      catch (Exception)
        throw new EntitySetException(413, "RequestTooLarge", "The request is too large");
      setContent(d, data.idup);
    }
    if (d.contentType.length == 0)
      d.contentType = "text/plain";
    if (query.get("sourceLanguage", "").length)
      d.source = query["sourceLanguage"];
    if (query.get("targetLanguage", "").length)
      d.target = query["targetLanguage"];
    d.source = languageOfSapCode(d.source);
    d.target = languageOfSapCode(d.target);
    return d;
  }

  /// As JSON or as the document itself.
  private static void writeDocument(HTTPServerRequest req, HTTPServerResponse res, string content, string contentType, string encoding,
    string source, string target, string fileName, bool json) @trusted {
    auto accept = req.headers.get("Accept", "");
    if (accept.length && accept != "*/*")
      json = accept.canFind("application/json") && plainMediaType(contentType) != "application/json";
    if (json)
      return res.writeJsonBody(Json([
        "contentType": Json(contentType), "encoding": Json(encoding.length ? encoding : "plain"), "sourceLanguage": Json(source),
        "targetLanguage": Json(target), "data": Json(content)
      ]));
    auto extension = extensionOfType(contentType);
    auto name = fileName.length ? fileName.chomp(fileExtension(fileName)) : "translation";
    auto ascii = name.map!(c => c > ' ' && c < 0x7f && c != '"' && c != '\\' && c != '/' && c != ';' ? c : '_').to!string;
    res.headers["Content-Language"] = target;
    res.headers["Source-Language"] = source;
    res.headers["X-Content-Type-Options"] = "nosniff";
    // never shown as a page of this origin
    res.headers["Content-Disposition"] = `attachment; filename="` ~ ascii ~ "_" ~ target ~ extension ~ `"`;
    if (encoding == "base64")
      res.writeBody(Base64.decode(content), plainMediaType(contentType));
    else
      res.writeBody(content, plainMediaType(contentType) ~ "; charset=UTF-8");
  }

  private static string fileExtension(string name) {
    auto dot = name.lastIndexOf('.');
    return dot > 0 ? name[dot .. $] : "";
  }

  void translate(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(writeScope);
      auto d = documentOf(req);
      TranslateDocumentRequest r = {tenantId: tenantOf(ctx), caller: caller, sourceLanguage: d.source, targetLanguage: d.target,
        content: d.content, contentType: d.contentType, encoding: d.encoding, maxCharacters: immediateLimit(d.source)};
      auto done = ports.translate.translateDocument(r);
      if (done.characterCount > immediateLimit(done.sourceLanguage)) // the language was not known before
        throw TranslationException.invalid("error.tooLong", "@field.content", immediateLimit(done.sourceLanguage).to!string);
      writeDocument(req, res, done.translatedContent, d.contentType, d.encoding, done.sourceLanguage, done.targetLanguage, d.fileName, d.json);
    });
  }

  // ── jobs ──────────────────────────────────────────────────────────────

  /// The documents of the caller, newest first.
  private TranslationJob[] own(const RequestContext ctx, const Caller caller) {
    return ports.jobs.list(tenantOf(ctx), caller).filter!(j => j.temporary && j.createdBy == actorOf(ctx)).array
      .sort!((a, b) => a.createdAt > b.createdAt).array;
  }

  private TranslationJob jobOf(HTTPServerRequest req, const RequestContext ctx, const Caller caller) {
    auto id = req.params["id"];
    auto job = ports.jobs.get(tenantOf(ctx), TranslationJobId(id), caller);
    if (!job.temporary || job.createdBy != actorOf(ctx))
      throw TranslationException.notFound("job", id);
    return job;
  }

  private static long usedBytes(const TranslationJob[] jobs) {
    return jobs.map!(j => cast(long)(j.content.length + j.translatedContent.length)).sum;
  }

  private static string stateOf(const TranslationJob j) {
    return j.isOpen ? "PENDING" : j.status == JobStatus.completed ? "DONE" : "ERROR";
  }

  private static Json jobJson(const TranslationJob j) {
    auto row = Json(["id": Json(j.id.value), "progress": Json(j.status == JobStatus.completed ? 1 : 0), "status": Json(stateOf(j))]);
    if (stateOf(j) == "ERROR")
      row["error"] = sapError("TranslationFailed", 500, j.statusMessage)["error"];
    return row;
  }

  void createJob(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(writeScope);
      auto d = documentOf(req);
      if (usedBytes(own(ctx, caller)) + d.content.length > documentQuota)
        throw new EntitySetException(429, "UserFileStorageQuotaExceeded", "The storage quota of the user is exceeded");
      Changes!JobInput input;
      JobInput i = {jobType: "document", sourceLanguage: d.source, targetLanguage: d.target, contentType: d.contentType, content: d.content,
        encoding: d.encoding, fileName: d.fileName, temporary: true};
      input.values = i;
      foreach (name; ["jobType", "sourceLanguage", "targetLanguage", "contentType", "content", "encoding", "fileName", "temporary"])
        input.set(name);
      auto job = ports.jobs.create(CreateCommand!JobInput(tenantOf(ctx), caller, "", input));
      res.headers["Location"] = documentApiRoot ~ "/translation/jobs/" ~ job.id.value;
      res.writeJsonBody(jobJson(job), 202);
    });
  }

  void show(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      auto job = jobOf(req, ctx, caller);
      auto ready = job.status == JobStatus.completed && req.query.get("enableRedirect", "true") != "false";
      if (ready)
        res.headers["Location"] = documentApiRoot ~ "/translation/jobs/" ~ job.id.value ~ "/result";
      res.writeJsonBody(jobJson(job), ready ? 303 : 200);
    });
  }

  void result(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      auto job = jobOf(req, ctx, caller);
      if (job.status != JobStatus.completed)
        throw new EntitySetException(424, "TranslationTaskNotFinished", "The translation is not finished");
      writeDocument(req, res, job.translatedContent, job.contentType, job.encoding, job.sourceLanguage, job.targetLanguage, job.fileName, false);
    });
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      size_t number(string name, size_t fallback) {
        auto text = req.query.get(name, "");
        try
          return text.length ? text.to!uint : fallback;
        catch (ConvException)
          throw TranslationException.invalid("error.importValue", name, text);
      }

      auto jobs = own(ctx, caller);
      auto j = Json.emptyObject;
      if (req.query.get("$count", "true") != "false")
        j["count"] = cast(long) jobs.length;
      auto rest = jobs[min(number("$skip", 0), $) .. $];
      j["value"] = rest[0 .. min(number("$top", 20), $)].map!((x) {
        auto row = jobJson(x);
        row["sourceFilename"] = x.fileName;
        row["sourceLanguage"] = x.sourceLanguage;
        row["targetLanguage"] = x.targetLanguage;
        row["sourceSize"] = cast(long)(x.encoding == "base64" ? x.content.length / 4 * 3 - x.content.count('=') : x.content.length);
        row["uploadedOn"] = isoTime(x.createdAt);
        return row;
      }).array;
      res.writeJsonBody(j);
    });
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      ports.jobs.remove(tenantOf(ctx), jobOf(req, ctx, caller).id, caller);
      res.writeVoidBody();
    });
  }

  void consumption(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      res.writeJsonBody(Json([
          "usedBytes": Json(usedBytes(own(ctx, caller))), "quotaBytes": Json(documentQuota), "maximumFileSizeBytes": Json(cast(long) maxBody)
        ]));
    });
  }

  /// Every language can be translated into every other one.
  void languages(HTTPServerRequest req, HTTPServerResponse res) {
    handle(req, res, (const RequestContext ctx, Caller caller) {
      caller.require(readScope);
      res.writeJsonBody(Json(["languages": Json(translationLanguages.map!(l => Json([
            "code": Json(regionalCode(l.id)), "name": Json(l.name),
            "to": Json(translationLanguages.filter!(o => o.id != l.id).map!(o => Json(regionalCode(o.id))).array)
          ])).array)]));
    });
  }
}

///
unittest {
  assert(immediateLimit("ja-JP") == 13_500 && immediateLimit("") == 40_000);
}
