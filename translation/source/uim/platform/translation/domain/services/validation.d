/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Pure validation rules shared by the entities.
module uim.platform.translation.domain.services.validation;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// "" or a plausible e-mail address (one @, a dot in the domain, no spaces).
void requireEmail(string email) {
  auto e = email.strip;
  auto at = e.indexOf('@');
  if (e.length && (at <= 0 || at != e.lastIndexOf('@') || !e[at + 1 .. $].canFind('.') || e.canFind(' ')
      || e[$ - 1] == '.' || e.length > 254))
    throw TranslationException.invalid("error.invalidEmail", email);
}

/// Throw invalid if a required text is empty (field: catalog key, e.g. "name").
void requireText(string value, string field) {
  if (value.strip.length == 0)
    throw TranslationException.invalid("error.required", "@field." ~ field);
}

/// Throw invalid if a text is longer than max characters.
void requireMaxLength(string value, size_t max, string field) {
  if (value.length > max)
    throw TranslationException.invalid("error.tooLong", "@field." ~ field, max.to!string);
}

/// Throw invalid if a number is outside [min, max].
void requireRange(long value, long min, long max, string field) {
  if (value < min || value > max)
    throw TranslationException.invalid("error.range", "@field." ~ field, min.to!string, max.to!string);
}

///
unittest {
  requireEmail("");
  requireEmail("ada@example.com");
  requireRange(5, 0, 5, "maxLength");
  assert(failsWith(TranslationErrorKind.invalid, () { requireEmail("ada@example"); }));
  assert(failsWith(TranslationErrorKind.invalid, () { requireText("  ", "name"); }));
  assert(failsWith(TranslationErrorKind.invalid, () { requireMaxLength("abc", 2, "name"); }));
}
