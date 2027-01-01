/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Text catalogs: "key=text" lines and templates with "{0}", "{1}", ….
module uim.platform.custom_domain.domain.types.texts;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

/// key=value lines; empty lines and lines starting with # are skipped.
string[string] parseProperties(string content) {
  string[string] texts;
  foreach (line; content.splitter('\n')) {
    auto eq = line.indexOf('=');
    if (eq > 0 && line[0] != '#')
      texts[line[0 .. eq].strip] = line[eq + 1 .. $].strip;
  }
  return texts;
}

/// Replace {0} … {9} by the arguments in one pass: placeholders inside of
/// arguments are data. Placeholders without an argument stay.
string fillPlaceholders(string text, const string[] args) {
  if (args.length == 0 || text.indexOf('{') < 0)
    return text;
  auto result = appender!string;
  for (size_t i = 0; i < text.length; i++) {
    if (i + 2 < text.length && text[i] == '{' && text[i + 2] == '}' && text[i + 1] >= '0' && text[i + 1] <= '9'
      && text[i + 1] - '0' < args.length) {
      result ~= args[text[i + 1] - '0'];
      i += 2;
    } else
      result ~= text[i];
  }
  return result[];
}

///
unittest {
  auto t = parseProperties("# comment\na=1\n\nb = x=y \n");
  assert(t.length == 2 && t["a"] == "1" && t["b"] == "x=y");
  assert(fillPlaceholders("{1} of {0} {2}", ["{1}", "ü"]) == "ü of {1} {2}");
}
