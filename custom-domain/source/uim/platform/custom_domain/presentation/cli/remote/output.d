/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Answers as tables for people.
module uim.platform.custom_domain.presentation.cli.remote.output;

import vibe.data.json : Json;
import uim.platform.custom_domain.base;

mixin(ShowModule!());

@safe:

/// A value on one line. Control characters, which could drive the terminal, become blanks.
string cellText(Json v) @trusted {
  string text;
  switch (v.type) {
  case Json.Type.null_, Json.Type.undefined:
    return "";
  case Json.Type.string:
    text = v.get!string;
    break;
  case Json.Type.array:
    string[] parts;
    foreach (e; v)
      parts ~= cellText(e);
    return parts.join(", ");
  default:
    text = v.toString;
  }
  return text.map!(c => c < 0x20 || (c >= 0x7f && c < 0xa0) ? dchar(' ') : c).to!string;
}

/// Rows with a heading, wide values cut.
string tableText(const Json[] rows, const string[] columns, size_t widest = 60) @trusted {
  string[][] cells = [columns.dup];
  foreach (r; rows)
    cells ~= columns.map!(c => c in r ? cellText(r[c]) : "").array;
  size_t[] widths = new size_t[columns.length];
  foreach (line; cells)
    foreach (i, ref c; line) {
      if (c.walkLength > widest)
        c = c.take(widest - 1).to!string ~ "…";
      widths[i] = max(widths[i], c.walkLength);
    }
  return cells.map!(line => line.enumerate.map!(c => c.value ~ " ".replicate(widths[c.index] - c.value.walkLength)).join("  ")
      .stripRight).join("\n");
}

/// One record: NAME  VALUE lines; texts with several lines are kept.
string recordText(Json record) @trusted {
  size_t width;
  string[2][] lines;
  foreach (string name, value; record) {
    auto text = value.type == Json.Type.string && value.get!string.canFind('\n')
      ? "\n" ~ value.get!string.strip.splitter('\n').map!(l => cellText(Json(l.idup))).join("\n") : value.type == Json.Type.object
      ? value.toString : cellText(value);
    lines ~= [name, text];
    width = max(width, name.length);
  }
  lines.sort!((a, b) => a[0] < b[0]);
  return lines.map!(l => (l[0] ~ " ".replicate(width - l[0].length) ~ "  " ~ l[1]).stripRight).join("\n");
}

private import std.range : enumerate, take;

///
unittest {
  auto rows = [Json(["id": Json("1"), "name": Json("Zoë")]), Json(["id": Json("22"), "name": Json("\x1b[2Jx")])];
  assert(tableText(rows, ["id", "name"]) == "id  name\n1   Zoë\n22   [2Jx");
  assert(recordText(Json(["b": Json(true), "aa": Json("x")])) == "aa  x\nb   true");
}
