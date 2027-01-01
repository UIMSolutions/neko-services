/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Nobody is logged in, or the login is not valid any more. HTTP 401.
module neko.services.auditlog.domain.exceptions.access;

import neko.service;
import neko.services.auditlog.domain;

@safe:

class AuthenticationRequiredException : AuditLogException {
  this(string msg = "Authentication is required", string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}

/// The caller is known but may not do this. HTTP 403.
class AccessDeniedException : AuditLogException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}

/// Too many failed logins. HTTP 429.
class TooManyAttemptsException : AuditLogException {
  this(string msg = "Too many failed logins, try again later", string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}

/// The addressed record does not exist in the caller's tenant. HTTP 404.
class RecordNotFoundException : AuditLogException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}

/// The record exists already. HTTP 409.
class RecordConflictException : AuditLogException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
  }
}
