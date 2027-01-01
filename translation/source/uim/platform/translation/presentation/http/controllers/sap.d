/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What the controllers of the SAP Translation Hub APIs have in common: paths, reading of JSON, answers.
module uim.platform.translation.presentation.http.controllers.sap;

import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string softwareApiRoot = "/translationhub/api/v2";
enum string documentApiRoot = "/document-translation/api/v1";

/// A failure in the words of an SAP API.
struct SapFailure {
  int status;
  TranslationException reason; /// null: not one of ours
  string code; /// of the service
  string message;
}

abstract class SapController {
  protected TranslationPorts ports;
  protected SecuritySetup security;
  protected size_t maxBody;

  this(TranslationPorts ports, SecuritySetup security, size_t maxBody) {
    this.ports = ports;
    this.security = security;
    this.maxBody = maxBody;
  }

  /// The error answer of the API.
  protected abstract Json failureBody(ref SapFailure f);

  /// action answers itself; a failure before its answer is reported in the style of the API.
  protected void handle(HTTPServerRequest req, HTTPServerResponse res, scope void delegate(const RequestContext, Caller) @safe action) @trusted {
    SapFailure f;
    res.headers["Cache-Control"] = "no-store";
    try {
      auto ctx = security.resolve(req, "rest");
      if (security.requireAuthentication && !ctx.authenticated)
        throw TranslationException.unauthorized("auth.tokenRequired");
      return action(ctx, security.callerOf(ctx));
    } catch (TranslationException e)
      f = SapFailure(statusOf(e.kind), e, codeOf(e.kind), localizedMessage(e));
    catch (EntitySetException e)
      f = SapFailure(e.status, null, e.code, localizedMessage(e));
    catch (Exception e) {
      logServiceEvent("error", "unhandled API error", Json(["path": Json(req.requestPath.toString), "error": Json(e.msg)]));
      f = SapFailure(500, null, "InternalError", localizedMessage(new Exception("Internal error")));
    }
    if (res.headerWritten)
      return;
    auto answer = failureBody(f); // may change the status
    res.writeJsonBody(answer, f.status);
  }

  protected Json bodyOf(HTTPServerRequest req) {
    return TranslationRestController.readJsonBody(req, maxBody);
  }
}

/// Ids made of digits are numbers in the SAP APIs.
Json sapId(string id) {
  return id.length && id.length < 16 && id[0] != '0' && id.all!(c => c >= '0' && c <= '9') ? Json(id.to!long) : Json(id);
}

/// "" → null
Json orNull(string text) {
  return text.length ? Json(text) : Json(null);
}

/// An id that may be sent as number or text.
string idOf(Json p, string key) {
  return key in p && p[key].type == Json.Type.int_ ? p[key].get!long.to!string : textOf(p, key);
}

/// Refuses members of a wrong type and, with onlyThese, unknown ones.
/// types: text, bool, number, texts, list, object, id; "" = anything.
void requireMembers(Json p, const string[string] types, bool onlyThese) @trusted {
  foreach (string name, v; p) {
    auto type = name in types;
    if (type is null) {
      if (onlyThese)
        throw TranslationException.invalid("Unknown property '" ~ name ~ "'");
      continue;
    }
    if (v.type == Json.Type.null_)
      continue;
    bool right;
    switch (*type) {
    case "text":
      right = v.type == Json.Type.string;
      break;
    case "bool":
      right = v.type == Json.Type.bool_;
      break;
    case "number":
      right = v.type == Json.Type.int_;
      break;
    case "id":
      right = v.type == Json.Type.int_ || v.type == Json.Type.string;
      break;
    case "texts":
      right = v.type == Json.Type.array && v[].all!(x => x.type == Json.Type.string);
      break;
    case "list":
      right = v.type == Json.Type.array && v[].all!(x => x.isObject);
      break;
    case "object":
      right = v.isObject;
      break;
    default:
      right = true;
    }
    if (!right)
      throw TranslationException.invalid("error.importValue", name, v.toString[0 .. min($, 60)].validText);
  }
}

/// A text that may have been cut within a character.
private string validText(string s) {
  import std.utf : byDchar;

  return s.byDchar.to!string;
}

///
unittest {
  assert(sapId("12").type == Json.Type.int_ && sapId("a1").type == Json.Type.string && idOf(Json(["x": Json(7)]), "x") == "7");
  auto p = Json(["a": Json("x"), "b": Json(1), "c": Json(null)]);
  requireMembers(p, ["a": "text", "b": "id", "c": "bool"], true);
  assert(failsWith(TranslationErrorKind.invalid, () { requireMembers(p, ["a": "text"], true); }));
  assert(failsWith(TranslationErrorKind.invalid, () { requireMembers(p, ["a": "number"], false); }));
}
