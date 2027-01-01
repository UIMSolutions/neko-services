/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Business exceptions. Driving adapters translate the kind into their
/// protocol (HTTP status).
module uim.platform.custom_domain.domain.exceptions.custom_domain;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// Category of a business failure.
enum CustomDomainErrorKind {
  invalid, /// malformed or incomplete input
  notFound, /// a referenced resource does not exist
  conflict, /// uniqueness or concurrent state conflict
  ruleViolation, /// a business rule forbids the operation
  unauthorized, /// missing or wrong credentials
  forbidden /// the caller lacks a scope
}

/// A failure with a message key and arguments of the catalog
/// (domain.exceptions.messages). `msg` is the English text; adapters render
/// it in the language of the caller with localized(). A plain English text
/// may be used in place of a key; it is translated by its pattern.
class CustomDomainException : Exception {
  CustomDomainErrorKind kind;
  string key; /// message key, or the English text itself
  string[] args; /// "@<key>" arguments are catalog terms

  this(CustomDomainErrorKind kind, string key, const string[] args = null, string file = __FILE__, size_t line = __LINE__) {
    super(renderMessage("en", key, args), file, line);
    this.kind = kind;
    this.key = key;
    this.args = args.dup;
  }

  /// The message in a language (unknown languages fall back to English).
  string localized(string language) const {
    return hasMessage(key) ? renderMessage(language, key, args) : translateText(msg, language);
  }

  static CustomDomainException invalid(string key, const string[] args...) {
    return new CustomDomainException(CustomDomainErrorKind.invalid, key, args);
  }

  static CustomDomainException notFound(string what) {
    return new CustomDomainException(CustomDomainErrorKind.notFound, what ~ " not found");
  }

  /// "<Term> '<id>' not found" — term: catalog term key ("user", "role", …).
  static CustomDomainException notFound(string term, string id) {
    return new CustomDomainException(CustomDomainErrorKind.notFound, "error.notFound", ["@term." ~ term, id]);
  }

  static CustomDomainException conflict(string key, const string[] args...) {
    return new CustomDomainException(CustomDomainErrorKind.conflict, key, args);
  }

  /// "<Term> '<id>' already exists"
  static CustomDomainException exists(string term, string id) {
    return new CustomDomainException(CustomDomainErrorKind.conflict, "error.exists", ["@term." ~ term, id]);
  }

  static CustomDomainException ruleViolation(string key, const string[] args...) {
    return new CustomDomainException(CustomDomainErrorKind.ruleViolation, key, args);
  }

  static CustomDomainException unauthorized(string key, const string[] args...) {
    return new CustomDomainException(CustomDomainErrorKind.unauthorized, key, args);
  }

  static CustomDomainException forbidden(string key, const string[] args...) {
    return new CustomDomainException(CustomDomainErrorKind.forbidden, key, args);
  }
}

/// Kind of the failure thrown by dg, or CustomDomainErrorKind.init with
/// `thrown == false` if dg completed (test helper).
bool failsWith(CustomDomainErrorKind kind, scope void delegate() @safe dg) {
  try
    dg();
  catch (CustomDomainException e)
    return e.kind == kind;
  return false;
}

///
unittest {
  assert(failsWith(CustomDomainErrorKind.notFound, () { throw CustomDomainException.notFound("Domain 'x'"); }));
  assert(!failsWith(CustomDomainErrorKind.conflict, () {}));
  assert(CustomDomainException.notFound("Domain 'x'").msg == "Domain 'x' not found");
  auto e = CustomDomainException.notFound("role", "ops");
  assert(e.msg == "Role 'ops' not found" && e.localized("de") == "Rolle 'ops' wurde nicht gefunden");
}
