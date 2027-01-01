/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Reads and writes the lines of a .properties file.
module uim.platform.translation.presentation.cli.remote.properties;

import uim.platform.translation.base;

mixin(ShowModule!());

@safe:

/// key=value lines: comments and blank lines are skipped, lines ending with a
/// single "\" continue, escapes such as \n stay as they are.
string[2][] readProperties(string text) {
  string[2][] result;
  string pending;
  foreach (raw; text.replace("\r", "").split("\n")) {
    auto line = pending ~ raw.stripLeft;
    pending = "";
    if (line.endsWith("\\") && !line.endsWith("\\\\")) {
      pending = line[0 .. $ - 1];
      continue;
    }
    auto t = line.strip;
    if (t.length == 0 || t[0] == '#' || t[0] == '!')
      continue;
    auto end = t.indexOfAny("=:");
    if (end > 0)
      result ~= [t[0 .. end].strip, t[end + 1 .. $].strip];
  }
  return result;
}

string propertiesLine(string key, string value) {
  return key ~ "=" ~ value.replace("\r", "").replace("\n", "\\n") ~ "\n";
}

///
unittest {
  assert(readProperties("# c\nbutton.save = Save\nmsg:Hello \\\n  world\n\n!x\n") == [["button.save", "Save"], ["msg", "Hello world"]]);
  assert(propertiesLine("a", "b\nc") == "a=b\\nc\n");
}
