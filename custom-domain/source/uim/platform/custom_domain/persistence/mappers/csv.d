/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// CSV (RFC 4180): comma separated, quoted where needed, first line = names.
///
/// Spreadsheets run texts starting with = + - @ as formulas. Such values get a
/// leading apostrophe, which reading removes again.
module uim.platform.custom_domain.persistence.mappers.csv;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class CsvExchangeFormat : IExchangeFormat {
  DataFormat format() const {
    return DataFormat.csv;
  }

  string encode(const ExchangeDocument d) {
    enforce(d.tables.length == 1, "a CSV text holds one table");
    auto table = d.tables[0];
    string[][] lines = [table.columns.dup];
    foreach (row; table.rows)
      lines ~= table.columns.map!(name => row.valueOf(name).asText).array;
    return writeCsv(lines);
  }

  ExchangeDocument decode(string text, string resource) {
    auto lines = readCsv(text);
    if (lines.length == 0)
      throw CustomDomainException.invalid("error.csv");
    auto table = ExchangeTable(resource, lines[0].map!(n => n.strip).array);
    foreach (line; lines[1 .. $]) {
      ExchangeRow row;
      foreach (i, name; table.columns)
        row[name] = ExchangeValue.of(i < line.length ? line[i] : "");
      table.rows ~= row;
    }
    return ExchangeDocument("", 0, [table]);
  }
}

string writeCsv(const string[][] rows) {
  auto text = appender!string;
  foreach (row; rows) {
    foreach (i, cell; row) {
      string value = cell;
      if (i > 0)
        text ~= ',';
      if (value.length && "=+-@\t\r'".canFind(value[0]))
        value = "'" ~ value;
      if (value.any!(c => c == ',' || c == '"' || c == '\n' || c == '\r'))
        text ~= `"` ~ value.replace(`"`, `""`) ~ `"`;
      else
        text ~= value;
    }
    text ~= "\r\n";
  }
  return text[];
}

/// Comma or semicolon (spreadsheets of many countries), whichever comes first in the head line.
string[][] readCsv(string text) {
  if (text.startsWith("\uFEFF"))
    text = text["\uFEFF".length .. $];
  auto comma = text.indexOf(','), semicolon = text.indexOf(';');
  auto separator = semicolon >= 0 && (comma < 0 || semicolon < comma) ? ';' : ',';
  string[][] rows;
  string[] row;
  auto value = appender!(char[]);
  bool quoted, wasQuoted;
  void endValue() {
    auto v = value[].idup;
    row ~= v.length > 1 && v[0] == '\'' && "=+-@\t\r'".canFind(v[1]) ? v[1 .. $] : v;
    value = appender!(char[]);
    wasQuoted = false;
  }

  void endRow() {
    if (row.length == 0 && value[].length == 0 && !wasQuoted)
      return; // empty line
    endValue();
    rows ~= row;
    row = null;
  }

  for (size_t i = 0; i < text.length; i++) {
    auto c = text[i];
    if (quoted) {
      if (c != '"')
        value ~= c;
      else if (i + 1 < text.length && text[i + 1] == '"') {
        value ~= '"';
        i++;
      } else
        quoted = false;
    } else if (c == '"' && value[].length == 0) {
      quoted = true;
      wasQuoted = true;
    } else if (c == separator)
      endValue();
    else if (c == '\n')
      endRow();
    else if (c != '\r')
      value ~= c;
  }
  if (quoted)
    throw CustomDomainException.invalid("error.csv");
  endRow();
  return rows;
}

///
unittest {
  auto rows = [["id", "text"], ["1", "a \"b\", c\nd"], ["", "=1+1"], ["'", "-"], ["x", ""]];
  assert(readCsv(writeCsv(rows)) == rows && writeCsv(rows).canFind("'=1+1"));
  assert(readCsv("\uFEFFa;b\n\n1,5;\"x;y\"\n") == [["a", "b"], ["1,5", "x;y"]]);
  assert(readCsv("").length == 0 && failsWith(CustomDomainErrorKind.invalid, () { readCsv("a,\"b"); }));
}
