/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Business exceptions. Driving adapters translate the kind into their
/// protocol (HTTP status).
module uim.platform.translation.domain.exceptions.translation;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Category of a business failure.
enum TranslationErrorKind {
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
class TranslationException : Exception {
  TranslationErrorKind kind;
  string key; /// message key, or the English text itself
  string[] args; /// "@<key>" arguments are catalog terms

  this(TranslationErrorKind kind, string key, const string[] args = null, string file = __FILE__, size_t line = __LINE__) {
    super(renderMessage("en", key, args), file, line);
    this.kind = kind;
    this.key = key;
    this.args = args.dup;
  }

  /// The message in a language (unknown languages fall back to English).
  string localized(string language) const {
    return hasMessage(key) ? renderMessage(language, key, args) : translateText(msg, language);
  }

  static TranslationException invalid(string key, const string[] args...) {
    return new TranslationException(TranslationErrorKind.invalid, key, args);
  }

  static TranslationException notFound(string what) {
    return new TranslationException(TranslationErrorKind.notFound, what ~ " not found");
  }

  /// "<Term> '<id>' not found" — term: catalog term key ("user", "role", …).
  static TranslationException notFound(string term, string id) {
    return new TranslationException(TranslationErrorKind.notFound, "error.notFound", ["@term." ~ term, id]);
  }

  static TranslationException conflict(string key, const string[] args...) {
    return new TranslationException(TranslationErrorKind.conflict, key, args);
  }

  /// "<Term> '<id>' already exists"
  static TranslationException exists(string term, string id) {
    return new TranslationException(TranslationErrorKind.conflict, "error.exists", ["@term." ~ term, id]);
  }

  static TranslationException ruleViolation(string key, const string[] args...) {
    return new TranslationException(TranslationErrorKind.ruleViolation, key, args);
  }

  static TranslationException unauthorized(string key, const string[] args...) {
    return new TranslationException(TranslationErrorKind.unauthorized, key, args);
  }

  static TranslationException forbidden(string key, const string[] args...) {
    return new TranslationException(TranslationErrorKind.forbidden, key, args);
  }
}

/// Kind of the failure thrown by dg, or TranslationErrorKind.init with
/// `thrown == false` if dg completed (test helper).
bool failsWith(TranslationErrorKind kind, scope void delegate() @safe dg) {
  try
    dg();
  catch (TranslationException e)
    return e.kind == kind;
  return false;
}

///
unittest {
  assert(failsWith(TranslationErrorKind.notFound, () { throw TranslationException.notFound("Domain 'x'"); }));
  assert(!failsWith(TranslationErrorKind.conflict, () {}));
  assert(TranslationException.notFound("Domain 'x'").msg == "Domain 'x' not found");
  auto e = TranslationException.notFound("role", "ops");
  assert(e.msg == "Role 'ops' not found" && e.localized("de") == "Rolle 'ops' wurde nicht gefunden");
}
