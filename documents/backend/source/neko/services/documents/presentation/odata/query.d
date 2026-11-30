/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Parser and evaluator for the supported OData v4 system query options:
/// $filter (eq ne gt ge lt le, contains/startswith/endswith, "and"),
/// $orderby (first key), $top, $skip, $count, $select.
module neko.services.documents.presentation.odata.query;

import std.algorithm : canFind, map, sort, startsWith, endsWith;
import std.array : array, split;
import std.conv : ConvException, to;
import std.string : indexOf, strip, toLower;
import std.uni : icmp;
import vibe.data.json;
import neko.services.documents.domain.exceptions;

@safe:

enum size_t maxPageSize = 1000;

struct FilterClause {
  /// "" (comparison) or contains | startswith | endswith
  string func;
  string field;
  /// eq ne gt ge lt le (for functions: "")
  string op;
  Json value;
}

struct ODataQuery {
  FilterClause[] filters;
  string orderBy;
  bool descending;
  size_t top = maxPageSize;
  size_t skip;
  bool count;
  string[] select;
}

ODataQuery parseQuery(string filter, string orderBy, string top, string skip, string count, string select) @trusted {
  ODataQuery q;
  if (filter.strip.length > 0)
    foreach (part; splitAnd(filter.strip))
      q.filters ~= parseClause(part);
  if (orderBy.strip.length > 0) {
    auto first = orderBy.split(",")[0].strip.split(" ");
    q.orderBy = first[0].strip;
    q.descending = first.length > 1 && first[$ - 1].strip.toLower == "desc";
  }
  try {
    if (top.length > 0)
      q.top = top.to!size_t > maxPageSize ? maxPageSize : top.to!size_t;
    if (skip.length > 0)
      q.skip = skip.to!size_t;
  } catch (ConvException)
    throw new ValidationException("$top and $skip must be non-negative integers");
  q.count = count == "true";
  if (select.strip.length > 0)
    q.select = select.split(",").map!(s => s.strip).array;
  return q;
}

/// Split on top-level " and " (outside quotes / parentheses).
private string[] splitAnd(string s) {
  string[] parts;
  int depth;
  bool quoted;
  size_t start;
  for (size_t i = 0; i < s.length; i++) {
    auto c = s[i];
    if (c == '\'')
      quoted = !quoted;
    else if (!quoted && c == '(')
      depth++;
    else if (!quoted && c == ')')
      depth--;
    else if (!quoted && depth == 0 && i + 5 <= s.length && icmp(s[i .. i + 5], " and ") == 0) {
      parts ~= s[start .. i];
      start = i + 5;
      i += 4;
    }
  }
  parts ~= s[start .. $];
  return parts;
}

private string unwrap(string s) {
  s = s.strip;
  while (s.length >= 2 && s[0] == '(' && s[$ - 1] == ')' && balanced(s[1 .. $ - 1]))
    s = s[1 .. $ - 1].strip;
  return s;
}

private bool balanced(string s) {
  int depth;
  bool quoted;
  foreach (c; s) {
    if (c == '\'')
      quoted = !quoted;
    else if (!quoted && c == '(')
      depth++;
    else if (!quoted && c == ')' && --depth < 0)
      return false;
  }
  return depth == 0;
}

private FilterClause parseClause(string raw) @trusted {
  import std.regex : ctRegex, matchFirst;

  auto s = unwrap(raw);
  if (auto m = matchFirst(s, ctRegex!(`^(contains|startswith|endswith)\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*('(?:[^']|'')*')\s*\)$`, "i")))
    return FilterClause(m[1].toLower, m[2], "", literal(m[3]));
  if (auto m = matchFirst(s, ctRegex!(`^([A-Za-z_][A-Za-z0-9_]*)\s+(eq|ne|gt|ge|lt|le)\s+(.+)$`, "i")))
    return FilterClause("", m[1], m[2].toLower, literal(m[3].strip));
  throw new ValidationException("Unsupported $filter expression: " ~ s);
}

private Json literal(string s) @trusted {
  import std.array : replace;

  if (s.length >= 2 && s[0] == '\'' && s[$ - 1] == '\'') {
    auto inner = s[1 .. $ - 1];
    if (inner.replace("''", "").canFind('\''))
      throw new ValidationException("Unsupported $filter expression (only 'and' is supported): " ~ s);
    return Json(inner.replace("''", "'"));
  }
  if (s == "true" || s == "false")
    return Json(s == "true");
  if (s == "null")
    return Json(null);
  try {
    if (s.canFind('.') || s.canFind('e') || s.canFind('E'))
      return Json(s.to!double);
    return Json(s.to!long);
  } catch (ConvException)
    throw new ValidationException("Invalid literal in $filter: " ~ s);
}

bool matchesAll(Json row, const FilterClause[] filters) @trusted {
  foreach (f; filters)
    if (!matches(row, f))
      return false;
  return true;
}

private bool matches(Json row, const ref FilterClause f) @trusted {
  auto v = row[f.field];
  if (f.func.length > 0) {
    auto needle = f.value.type == Json.Type.string ? f.value.get!string.toLower : "";
    string hay;
    if (v.type == Json.Type.string)
      hay = v.get!string.toLower;
    else if (v.type == Json.Type.array) // collection contains
      return v.byValue.canFind!(e => e.type == Json.Type.string && e.get!string.toLower.indexOf(needle) >= 0);
    else
      return false;
    switch (f.func) {
    case "contains": return hay.indexOf(needle) >= 0;
    case "startswith": return hay.startsWith(needle);
    default: return hay.endsWith(needle);
    }
  }
  auto c = compare(v, f.value);
  switch (f.op) {
  case "eq": return c == 0;
  case "ne": return c != 0;
  case "gt": return c > 0;
  case "ge": return c >= 0;
  case "lt": return c < 0;
  default: return c <= 0;
  }
}

/// Total order over JSON scalars (numbers may be strings when IEEE754Compatible).
int compare(Json a, Json b) @trusted {
  bool isNum(Json x) {
    return x.type == Json.Type.int_ || x.type == Json.Type.float_;
  }

  double num(Json x) {
    if (x.type == Json.Type.int_) return cast(double) x.get!long;
    if (x.type == Json.Type.float_) return x.get!double;
    return x.get!string.to!double;
  }

  if (a.type == Json.Type.null_ || a.type == Json.Type.undefined)
    return (b.type == Json.Type.null_ || b.type == Json.Type.undefined) ? 0 : -1;
  if (b.type == Json.Type.null_)
    return 1;
  try {
    if (isNum(a) || isNum(b)) {
      auto x = num(a), y = num(b);
      return x < y ? -1 : (x > y ? 1 : 0);
    }
  } catch (Exception) {
  }
  if (a.type == Json.Type.bool_ && b.type == Json.Type.bool_)
    return cast(int) a.get!bool - cast(int) b.get!bool;
  auto x = a.type == Json.Type.string ? a.get!string : a.toString;
  auto y = b.type == Json.Type.string ? b.get!string : b.toString;
  return x < y ? -1 : (x > y ? 1 : 0);
}

/// Apply filter, order and paging; returns the page and the total match count.
Json[] applyQuery(Json[] rows, const ref ODataQuery q, out size_t total) @trusted {
  Json[] hits;
  foreach (r; rows)
    if (matchesAll(r, q.filters))
      hits ~= r;
  if (q.orderBy.length > 0) {
    auto key = q.orderBy;
    if (q.descending)
      hits.sort!((a, b) => compare(a[key], b[key]) > 0);
    else
      hits.sort!((a, b) => compare(a[key], b[key]) < 0);
  }
  total = hits.length;
  if (q.skip >= hits.length)
    return null;
  auto end = q.skip + q.top < hits.length ? q.skip + q.top : hits.length;
  return hits[q.skip .. end];
}

///
unittest {
  auto q = parseQuery("(level eq 'error') and contains(message,'it''s') and timestamp ge 10",
      "timestamp desc", "2", "0", "true", "");
  assert(q.filters.length == 3);
  assert(q.filters[0].field == "level" && q.filters[0].op == "eq" && q.filters[0].value.get!string == "error");
  assert(q.filters[1].func == "contains" && q.filters[1].value.get!string == "it's");
  assert(q.filters[2].value.get!long == 10);
  assert(q.descending && q.top == 2 && q.count);

  Json[] rows = [
    parseJsonString(`{"level":"error","message":"It's broken","timestamp":"20"}`),
    parseJsonString(`{"level":"error","message":"it's ok","timestamp":30}`),
    parseJsonString(`{"level":"info","message":"it's fine","timestamp":40}`),
    parseJsonString(`{"level":"error","message":"other","timestamp":50}`),
  ];
  size_t total;
  auto page = applyQuery(rows, q, total);
  assert(total == 2 && page.length == 2); // case-insensitive contains, numeric string compare
  assert(page[0]["timestamp"].get!long == 30);

  bool failed;
  try parseQuery("level eq 'a' or level eq 'b'", "", "", "", "", ""); catch (ValidationException) failed = true;
  assert(failed);
  assert(parseQuery("", "", "5000", "", "", "").top == maxPageSize);
}
