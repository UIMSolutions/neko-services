/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Only uploads may be large. The HTTP server accepts requests up to the
/// upload limit; this handler refuses all other requests over their limit
/// before anybody parses or stores them.
module uim.platform.custom_domain.presentation.http.security.body_limit;

import vibe.http.common : HTTPMethod;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, HTTPServerRequestDelegate;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Error answer of the HTTP adapters: {"error": {"code", "message"}}.
void writeErrorBody(HTTPServerResponse res, int status, string code, string message) {
  res.headers["Cache-Control"] = "no-store";
  res.writeJsonBody(Json(["error": Json(["code": Json(code), "message": Json(message)])]), status);
}

/// Refuses requests over the limit of their path; the handler sees all others.
HTTPServerRequestDelegate withBodyLimit(HTTPServerRequestDelegate handler, size_t delegate(string path) @safe limitOf) {
  return (HTTPServerRequest req, HTTPServerResponse res) @safe {
    if (req.method != HTTPMethod.GET && req.method != HTTPMethod.HEAD) {
      if ("Transfer-Encoding" in req.headers) // without a length only the limit of the server would apply
        return writeErrorBody(res, 411, "LengthRequired", "Send a Content-Length");
      ulong length;
      try
        length = req.headers.get("Content-Length", "0").strip.to!ulong;
      catch (ConvException)
        return writeErrorBody(res, 400, "BadRequest", "Content-Length is not a number");
      if (length > limitOf(req.requestPath.toString))
        return writeErrorBody(res, 413, "PayloadTooLarge", "The request is too large");
    }
    handler(req, res);
  };
}
