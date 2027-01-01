/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Protection against deeply nested JSON: the parser is recursive.
module uim.platform.translation.domain.services.nesting;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

/// Deepest accepted nesting of a JSON text.
enum size_t maxJsonDepth = 64;

/// Nesting depth of objects and arrays in a JSON text (brackets in strings do not count).
size_t nestingDepth(string text) pure nothrow @nogc {
  size_t depth, deepest;
  bool quoted, escaped;
  foreach (char c; text) {
    if (escaped)
      escaped = false;
    else if (quoted) {
      if (c == '\\')
        escaped = true;
      else if (c == '"')
        quoted = false;
    } else if (c == '"')
      quoted = true;
    else if (c == '{' || c == '[') {
      if (++depth > deepest)
        deepest = depth;
    } else if ((c == '}' || c == ']') && depth > 0)
      depth--;
  }
  return deepest;
}

void requireJsonDepth(string text) {
  if (nestingDepth(text) > maxJsonDepth)
    throw TranslationException.invalid("error.jsonDepth", "JSON", maxJsonDepth.to!string);
}

///
unittest {
  assert(nestingDepth(`{"a":[1,{"b":"[[["}]}`) == 3 && nestingDepth("") == 0);
  assert(failsWith(TranslationErrorKind.invalid, () { requireJsonDepth("[".replicate(65)); }));
}
