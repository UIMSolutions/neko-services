/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.errors;

import vibe.http.common : HTTPStatusException;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.web.rest : RestErrorInformation;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.odata;
import neko.services.auditlog.presentation.rest;

@safe:

/// HTTP status of an exception.
int statusOf(Exception e) {
  if (cast(AuthenticationRequiredException) e)
    return 401;
  if (cast(AccessDeniedException) e)
    return 403;
  if (cast(RecordNotFoundException) e)
    return 404;
  if (cast(RecordConflictException) e)
    return 409;
  if (cast(TooManyAttemptsException) e)
    return 429;
  if (cast(AuditValidationException) e)
    return 400;
  if (auto h = cast(HTTPStatusException) e)
    return h.status;
  return 500;
}

/// Text for the user, in their language. Internal errors are logged, not shown.
string messageOf(Exception e) {
  auto t = requestScope.translator;
  if (statusOf(e) < 500)
    return t.message(e.msg);
  logError("auditlog: %s (%s:%s)", e.msg, e.file, e.line);
  return t("An internal error occurred");
}

/// Use cases report expected failures as results. This turns them into exceptions.
UsecaseResult demand(UsecaseResult r) {
  if (r.isSuccess)
    return r;
  if (r.code == 404 || r.message.endsWith("not found"))
    throw new RecordNotFoundException(r.message);
  if (r.message.canFind("already exists"))
    throw new RecordConflictException(r.message);
  throw new AuditValidationException(r.message.length ? r.message : "The request failed");
}

void writeRestError(HTTPServerRequest req, HTTPServerResponse res, RestErrorInformation error) {
  auto body_ = Json.emptyObject;
  body_["statusMessage"] = messageOf(error.exception);
  auto status = statusOf(error.exception);
  // vibe reports unreadable input with its own status
  res.statusCode = status == 500 && error.statusCode < 500 ? error.statusCode : status;
  res.writeBody(body_.toString, "application/json");
}
