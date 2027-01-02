/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Shared helpers of the HTTP adapters: error mapping, JSON (de)serialization,
/// query parameter parsing.
module neko.services.documents.presentation.http.support;

import std.algorithm : map;
import std.array : array;
import std.conv : ConvException, to;
import vibe.core.log;
import vibe.data.json;
import vibe.http.server;
import neko.services.documents.domain;

@safe:

/// Run `action`; map exceptions to an OData-style error body:
/// `{"error": {"code": "...", "message": "...", "details": [{"message": "..."}]}}`.
void respond(HTTPServerResponse res, scope void delegate() @safe action) {
  try {
    action();
  } catch (ValidationException e) {
    sendError(res, 400, "VALIDATION_FAILED", e.msg, e.errors);
  } catch (AuthenticationException e) {
    res.headers["WWW-Authenticate"] = `Bearer realm="neko-documents"`;
    sendError(res, 401, "UNAUTHORIZED", e.msg);
  } catch (AccessDeniedException e) {
    sendError(res, 403, "FORBIDDEN", e.msg);
  } catch (NotFoundException e) {
    sendError(res, 404, "NOT_FOUND", e.msg);
  } catch (ConflictException e) {
    sendError(res, 409, "CONFLICT", e.msg);
  } catch (JSONException e) {
    sendError(res, 400, "BAD_REQUEST", "Malformed JSON: " ~ e.msg);
  } catch (ConvException e) {
    sendError(res, 400, "BAD_REQUEST", "Invalid parameter: " ~ e.msg);
  } catch (PayloadTooLargeException e) {
    sendError(res, 413, "PAYLOAD_TOO_LARGE", e.msg);
  } catch (HTTPStatusException e) {
    sendError(res, e.status, "HTTP_" ~ e.status.to!string, e.msg);
  } catch (Exception e) {
    logError("unhandled error: %s", (() @trusted => e.toString)());
    sendError(res, 500, "INTERNAL_ERROR", "Internal server error");
  }
}

void sendError(HTTPServerResponse res, int status, string code, string message, const string[] details = null) {
  if (res.headerWritten)
    return;
  auto error = Json.emptyObject;
  error["code"] = code;
  error["message"] = message;
  if (details.length > 1)
    error["details"] = Json(details.map!((d) { auto j = Json.emptyObject; j["message"] = d; return j; }).array);
  auto body = Json.emptyObject;
  body["error"] = error;
  res.writeJsonBody(body, status);
}

void sendJson(T)(HTTPServerResponse res, T value, int status = 200) {
  static if (is(T == Json))
    res.writeJsonBody(value, status);
  else
    res.writeJsonBody(serializeToJson(value), status);
}

/// `{"value": [...], "count": n}`
void sendList(T)(HTTPServerResponse res, T[] items, size_t total = size_t.max) {
  auto body = Json.emptyObject;
  body["value"] = serializeToJson(items);
  body["count"] = total == size_t.max ? items.length : total;
  res.writeJsonBody(body, 200);
}

/// The request body as JSON object (400 otherwise).
Json bodyObject(HTTPServerRequest req) {
  auto body = req.json;
  if (body.type != Json.Type.object)
    throw new ValidationException("A JSON object body with Content-Type application/json is expected");
  return body;
}

/// Deserialize the request body into `T`. Fields missing in the body are
/// taken from `base` (default: `T.init`), unknown fields are ignored —
/// this gives PATCH semantics when `base` is the stored value.
T readBody(T)(HTTPServerRequest req, Json base = Json.undefined) {
  return overlay!T(bodyObject(req), base);
}

T overlay(T)(Json body, Json base = Json.undefined) @trusted {
  if (base.type == Json.Type.undefined)
    base = serializeToJson(T.init);
  foreach (string key, value; body)
    if (key in base)
      base[key] = value;
  try
    return deserializeJson!T(base);
  catch (Exception e)
    throw new ValidationException("Invalid request body: " ~ e.msg);
}

/// Integer query parameter with default.
long queryLong(HTTPServerRequest req, string name, long fallback = 0) {
  auto raw = req.query.get(name, "");
  if (raw.length == 0)
    return fallback;
  try
    return raw.to!long;
  catch (ConvException)
    throw new ValidationException("Query parameter '" ~ name ~ "' must be an integer");
}

string clientAddressOf(HTTPServerRequest req) {
  auto forwarded = req.headers.get("X-Forwarded-For", "");
  if (forwarded.length > 0) {
    import std.string : indexOf, strip;

    auto comma = forwarded.indexOf(',');
    return (comma >= 0 ? forwarded[0 .. comma] : forwarded).strip;
  }
  return req.clientAddress.toAddressString;
}

/// Request body larger than allowed (→ 413).
class PayloadTooLargeException : Exception {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}

/// Build the PATCH base for an input type `T` from the stored view: every
/// field of `T` that the view also has is pre-filled, then the body is overlaid.
T patchInput(T)(Json body, Json current) @trusted {
  auto base = serializeToJson(T.init);
  foreach (string key, value; base)
    if (current[key].type != Json.Type.undefined)
      base[key] = current[key];
  return overlay!T(body, base);
}

/// The raw request body (binary uploads), at most `maxBytes`.
immutable(ubyte)[] readRawBody(HTTPServerRequest req, long maxBytes) @trusted {
  import vibe.stream.operations : readAll;

  auto declared = req.headers.get("Content-Length", "");
  if (declared.length > 0) {
    long n;
    try
      n = declared.to!long;
    catch (ConvException)
      throw new ValidationException("Invalid Content-Length");
    if (n > maxBytes)
      throw new PayloadTooLargeException("Upload exceeds the maximum size of " ~ maxBytes.to!string ~ " bytes");
  }
  try
    return cast(immutable(ubyte)[]) req.bodyReader.readAll(cast(size_t) maxBytes + 1);
  catch (Exception e)
    throw new PayloadTooLargeException("Upload exceeds the maximum size of " ~ maxBytes.to!string ~ " bytes");
}

/// Boolean query parameter ("true" / "1" / "yes").
bool queryBool(HTTPServerRequest req, string name, bool fallback = false) {
  auto raw = req.query.get(name, "");
  if (raw.length == 0)
    return fallback;
  return raw == "true" || raw == "1" || raw == "yes";
}

/// MIME types that are safe to render inline in the browser (no active content).
bool isInlineSafe(string mimeType) pure {
  import std.algorithm : canFind;

  return ["application/pdf", "image/png", "image/jpeg", "image/gif", "image/webp", "text/plain"].canFind(mimeType);
}

/// Send binary content as a download. Active content (HTML, SVG, …) is never
/// rendered inline and is sandboxed by CSP.
void sendContent(HTTPServerResponse res, string fileName, string mimeType, string checksum, string versionLabel,
    const(ubyte)[] data, bool inline) @trusted {
  import std.uri : encodeComponent;

  auto disposition = inline && isInlineSafe(mimeType) ? "inline" : "attachment";
  char[] ascii;
  foreach (dchar c; fileName)
    ascii ~= (c >= 0x20 && c < 0x7f && c != '"' && c != '\\') ? cast(char) c : '_';
  res.headers["Content-Disposition"] = disposition ~ `; filename="` ~ ascii.idup ~ `"; filename*=UTF-8''` ~ encodeComponent(fileName);
  res.headers["Content-Security-Policy"] = "sandbox; default-src 'none'";
  res.headers["Cache-Control"] = "private, no-store";
  if (checksum.length > 0)
    res.headers["ETag"] = `"` ~ checksum ~ `"`;
  if (versionLabel.length > 0)
    res.headers["X-Version-Label"] = versionLabel;
  res.writeBody(data, mimeType.length > 0 ? mimeType : "application/octet-stream");
}

///
unittest {
  struct Sample {
    string name;
    int size = 3;
    bool flag;
  }

  auto s = overlay!Sample(parseJsonString(`{"name": "x", "unknown": 1}`));
  assert(s.name == "x" && s.size == 3);
  auto base = serializeToJson(Sample("keep", 7, true));
  auto patched = overlay!Sample(parseJsonString(`{"size": 9}`), base);
  assert(patched.name == "keep" && patched.size == 9 && patched.flag);

  bool failed;
  try overlay!Sample(parseJsonString(`{"size": "nine"}`)); catch (ValidationException) failed = true;
  assert(failed);
}
