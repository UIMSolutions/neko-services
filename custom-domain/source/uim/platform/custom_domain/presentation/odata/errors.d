/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translate business exceptions to the protocol neutral EntitySetException.
module uim.platform.custom_domain.presentation.odata.errors;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// HTTP status of an error kind.
int statusOf(CustomDomainErrorKind kind) pure nothrow {
  final switch (kind) {
  case CustomDomainErrorKind.invalid:
    return 400;
  case CustomDomainErrorKind.unauthorized:
    return 401;
  case CustomDomainErrorKind.forbidden:
    return 403;
  case CustomDomainErrorKind.notFound:
    return 404;
  case CustomDomainErrorKind.conflict:
    return 409;
  case CustomDomainErrorKind.ruleViolation:
    return 422;
  }
}

string codeOf(CustomDomainErrorKind kind) pure nothrow {
  final switch (kind) {
  case CustomDomainErrorKind.invalid:
    return "BadRequest";
  case CustomDomainErrorKind.unauthorized:
    return "Unauthorized";
  case CustomDomainErrorKind.forbidden:
    return "Forbidden";
  case CustomDomainErrorKind.notFound:
    return "NotFound";
  case CustomDomainErrorKind.conflict:
    return "Conflict";
  case CustomDomainErrorKind.ruleViolation:
    return "BusinessRuleViolation";
  }
}

/// With the message in the caller's language.
EntitySetException toEntitySetException(CustomDomainException e) {
  return new EntitySetException(statusOf(e.kind), codeOf(e.kind), localizedMessage(e));
}

/// Run dg, translating CustomDomainException (and localizing engine errors).
T translated(T)(scope T delegate() @safe dg) {
  try
    return dg();
  catch (CustomDomainException e)
    throw toEntitySetException(e);
  catch (EntitySetException e)
    throw new EntitySetException(e.status, e.code, localizedMessage(e));
}

///
unittest {
  bool caught;
  try
    translated!int(delegate int() { throw CustomDomainException.ruleViolation("nope"); });
  catch (EntitySetException e)
    caught = e.status == 422 && e.code == "BusinessRuleViolation";
  assert(caught);
}
