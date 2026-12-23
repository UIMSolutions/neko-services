/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Business exceptions; `status` is the HTTP status the presentation maps them to.
module uim.platform.portal.domain.exceptions.portal;

@safe:

class PortalException : Exception {
  int status;
  /// Translation key of the message (the web interface translates it).
  string key;

  this(string msg, int status, string key = "", string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, file, line);
    this.status = status;
    this.key = key;
  }
}

class ValidationException : PortalException {
  this(string msg, string key = "error.validation", string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, 422, key, file, line);
  }
}

class NotFoundException : PortalException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, 404, "error.notFound", file, line);
  }
}

class ConflictException : PortalException {
  this(string msg, string key = "error.conflict", string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, 409, key, file, line);
  }
}

class ForbiddenException : PortalException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, 403, "error.forbidden", file, line);
  }
}

class UnauthorizedException : PortalException {
  this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
    super(msg, 401, "error.unauthorized", file, line);
  }
}

/// Throw a ValidationException unless `condition` holds.
void validate(bool condition, lazy string msg, string key = "error.validation") pure {
  if (!condition)
    throw new ValidationException(msg, key);
}
