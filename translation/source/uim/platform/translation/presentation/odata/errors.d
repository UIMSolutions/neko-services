/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translate business exceptions to the protocol neutral EntitySetException.
module uim.platform.translation.presentation.odata.errors;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// HTTP status of an error kind.
int statusOf(TranslationErrorKind kind) pure nothrow {
  final switch (kind) {
  case TranslationErrorKind.invalid:
    return 400;
  case TranslationErrorKind.unauthorized:
    return 401;
  case TranslationErrorKind.forbidden:
    return 403;
  case TranslationErrorKind.notFound:
    return 404;
  case TranslationErrorKind.conflict:
    return 409;
  case TranslationErrorKind.ruleViolation:
    return 422;
  }
}

string codeOf(TranslationErrorKind kind) pure nothrow {
  final switch (kind) {
  case TranslationErrorKind.invalid:
    return "BadRequest";
  case TranslationErrorKind.unauthorized:
    return "Unauthorized";
  case TranslationErrorKind.forbidden:
    return "Forbidden";
  case TranslationErrorKind.notFound:
    return "NotFound";
  case TranslationErrorKind.conflict:
    return "Conflict";
  case TranslationErrorKind.ruleViolation:
    return "BusinessRuleViolation";
  }
}

/// With the message in the caller's language.
EntitySetException toEntitySetException(TranslationException e) {
  return new EntitySetException(statusOf(e.kind), codeOf(e.kind), localizedMessage(e));
}

/// Run dg, translating TranslationException (and localizing engine errors).
T translated(T)(scope T delegate() @safe dg) {
  try
    return dg();
  catch (TranslationException e)
    throw toEntitySetException(e);
  catch (EntitySetException e)
    throw new EntitySetException(e.status, e.code, localizedMessage(e));
}

///
unittest {
  bool caught;
  try
    translated!int(delegate int() { throw TranslationException.ruleViolation("nope"); });
  catch (EntitySetException e)
    caught = e.status == 422 && e.code == "BusinessRuleViolation";
  assert(caught);
}
