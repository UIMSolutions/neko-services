/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The content of exports and imports, independent of the file format.
module uim.platform.translation.application.dtos.exchange;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

enum ValueKind {
  missing,
  text, /// also numbers and flags of formats without types (CSV, YAML)
  number,
  flag, /// "true" or "false"
  list,
  rows /// the translations of a text
}

struct ExchangeValue {
  ValueKind kind;
  string text;
  string[] list;
  ExchangeValue[string][] rows;

  static ExchangeValue of(string text) {
    return ExchangeValue(ValueKind.text, text);
  }

  static ExchangeValue of(long number) {
    return ExchangeValue(ValueKind.number, number.to!string);
  }

  static ExchangeValue of(bool flag) {
    return ExchangeValue(ValueKind.flag, flag ? "true" : "false");
  }

  static ExchangeValue of(const string[] list) {
    return ExchangeValue(ValueKind.list, "", list.dup);
  }

  /// Nested rows. They hold no rows themselves.
  static ExchangeValue of(ExchangeValue[string][] rows) {
    ExchangeValue v;
    v.kind = ValueKind.rows;
    v.rows = rows;
    return v;
  }

  ExchangeValue dup() const {
    ExchangeValue[string][] copies;
    foreach (row; rows) {
      ExchangeValue[string] copy;
      foreach (name, value; row)
        copy[name] = value.dup;
      copies ~= copy;
    }
    return ExchangeValue(kind, text, list.dup, copies);
  }

  /// A list, or its text form separated by commas.
  string[] asList() const {
    if (kind == ValueKind.list)
      return list.dup;
    return text.splitter(",").map!(s => s.strip).filter!(s => s.length > 0).array;
  }

  string asText() const {
    return kind == ValueKind.list ? list.join(",") : text;
  }
}

/// Attribute → value.
alias ExchangeRow = ExchangeValue[string];

struct ExchangeTable {
  string resource;
  string[] columns; /// order of the attributes (encoding)
  ExchangeRow[] rows;
}

struct ExchangeDocument {
  string tenant;
  long createdAt; /// std time
  ExchangeTable[] tables;
}

/// The value of an attribute (missing if it is not there).
ExchangeValue valueOf(const ExchangeRow row, string name) {
  if (auto v = name in row)
    return v.dup;
  return ExchangeValue.init;
}

///
unittest {
  ExchangeRow row = ["a": ExchangeValue.of("x, y,"), "n": ExchangeValue.of(5L), "f": ExchangeValue.of(true)];
  assert(row.valueOf("a").asList == ["x", "y"] && row.valueOf("n").text == "5" && row.valueOf("f").text == "true");
  assert(row.valueOf("b").kind == ValueKind.missing && ExchangeValue.of(["p", "q"]).asText == "p,q");
  auto nested = ["t": ExchangeValue.of([row])].valueOf("t");
  assert(nested.kind == ValueKind.rows && nested.rows[0].valueOf("n").text == "5");
}
