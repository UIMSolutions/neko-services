/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translates the texts of a JSON document. Everything else stays as it is
/// written: names, numbers of any size, the order of the members, the layout.
module uim.platform.translation.application.services.json_text;

import std.json : JSONOptions, JSONValue, parseJSON;
import std.utf : byCodeUnit;
import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// Passes every string value (not the names of the members) through one.
string translateJsonText(string content, scope string delegate(string) @safe one) {
  requireJsonDepth(content); // before a recursive parser sees it
  try
    parseJSON(withoutLongNumbers(content), -1, JSONOptions.strictParsing);
  catch (Exception) // JSONException, or ConvException for 1e999
    throw TranslationException.invalid("error.documentJson");

  auto o = appender!string;
  size_t i;
  while (i < content.length) {
    if (content[i] != '"') {
      o ~= content[i++];
      continue;
    }
    auto start = i++;
    while (content[i] != '"')
      i += content[i] == '\\' ? 2 : 1;
    auto literal = content[start .. ++i];
    o ~= content[i .. $].stripLeft.startsWith(":") ? literal : literalOf(one(textOf(literal)));
  }
  return o[];
}

/// The parser only knows integers of 64 bits. For its check two digits are as good as 20.
private string withoutLongNumbers(string content) {
  auto o = appender!string;
  bool inText;
  for (size_t i = 0; i < content.length;) {
    auto digits = inText ? 0 : content[i .. $].byCodeUnit.countUntil!(c => c < '0' || c > '9');
    if (digits < 0)
      digits = content.length - i;
    if (digits > 0) {
      o ~= content[i .. i + (digits > 18 ? 2 : digits)];
      i += digits;
      continue;
    }
    if (content[i] == '"')
      inText = !inText;
    auto length = inText && content[i] == '\\' && i + 1 < content.length ? 2 : 1;
    o ~= content[i .. i + length];
    i += length;
  }
  return o[];
}

private string textOf(string literal) @trusted {
  return parseJSON(literal).str;
}

private string literalOf(string text) @trusted {
  return JSONValue(text).toString(JSONOptions.doNotEscapeSlashes);
}

///
unittest {
  string up(string s) @safe {
    return s.toUpper;
  }

  assert(translateJsonText(`{"b": "x \"y\" \\", "a" : ["é/", 1.50, 12345678901234567890123, null, true], "": ""}`, &up)
      == `{"b": "X \"Y\" \\", "a" : ["É/", 1.50, 12345678901234567890123, null, true], "": ""}`);
  assert(translateJsonText(`"a\u00e9\n"`, &up) == "\"AÉ\\n\"");
  foreach (wrong; ["", "{", `{"a": x}`, `["a"] b`, `"open`, `"a\`, "[1e999]"])
    assert(failsWith(TranslationErrorKind.invalid, () { translateJsonText(wrong, &up); }), wrong);
}
