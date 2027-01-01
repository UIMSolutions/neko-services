/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.formats.csv_format;

import std.csv : csvReader, CSVException, Malformed;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

/// Comma-separated values with a header line. Lists are JSON text in one cell.
class CsvRecordFormat : IRecordFormat {
  string name() {
    return "csv";
  }

  string mimeType() {
    return "text/csv; charset=utf-8";
  }

  string write(Json[] records) {
    string[] columns;
    bool[string] known;
    foreach (r; records)
      foreach (string key, Json _; r.byKeyValue)
        if (key !in known) {
          known[key] = true;
          columns ~= key;
        }
    columns.sort();
    auto text = columns.map!(c => quoted(c)).join(",") ~ "\r\n";
    foreach (r; records)
      text ~= columns.map!((c) {
        auto v = c in r;
        if (v is null || v.type == Json.Type.null_ || v.type == Json.Type.undefined)
          return "";
        return quoted(protect(v.type == Json.Type.string ? v.get!string : v.toString));
      }).join(",") ~ "\r\n";
    return text;
  }

  Json[] read(string text) @trusted {
    if (text.startsWith("\uFEFF")) // Excel
      text = text["\uFEFF".length .. $];
    if (text.strip.length == 0)
      return null;
    Json[] records;
    try {
      auto reader = csvReader!(string[string], Malformed.throwException)(text, null);
      foreach (row; reader) {
        auto r = Json.emptyObject;
        foreach (key, value; row)
          r[key] = unprotect(value);
        records ~= r;
      }
    } catch (CSVException e)
      throw new AuditValidationException("This is not valid CSV: " ~ e.msg);
    return records;
  }

  /// Spreadsheets run cells that start like this as formulas, and log
  /// messages can come from attackers. A leading quote turns that off.
  private static bool looksLikeFormula(string cell) {
    return cell.length > 0 && "=+-@\t\r".canFind(cell[0]);
  }

  private static string protect(string cell) {
    return looksLikeFormula(cell) || cell.startsWith("'") ? "'" ~ cell : cell;
  }

  private static string unprotect(string cell) {
    return cell.length > 1 && cell[0] == '\'' && (looksLikeFormula(cell[1 .. $]) || cell[1] == '\'') ? cell[1 .. $] : cell;
  }

  private static string quoted(string cell) {
    if (cell.canFind(',') || cell.canFind('"') || cell.canFind('\n') || cell.canFind('\r'))
      return '"' ~ cell.replace("\"", "\"\"") ~ '"';
    return cell;
  }
}
///
unittest {
  auto records = [Json(["id": Json("1"), "message": Json("=cmd, \"x\"\nline"), "names": Json([Json("a")])])];
  foreach (IRecordFormat f; [cast(IRecordFormat) new JsonRecordFormat, new YamlRecordFormat, new CsvRecordFormat]) {
    auto back = f.read(f.write(records));
    assert(back.length == 1, f.name);
    assert(fieldString(back[0], "message") == "=cmd, \"x\"\nline", f.name);
    assert(fieldString(back[0], "id") == "1", f.name);
    assert(fieldStrings(back[0], "names") == ["a"], f.name);
  }
  assert((new CsvRecordFormat).write(records).canFind("'=cmd"));
}
