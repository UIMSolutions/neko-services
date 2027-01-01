/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Exports as JSON. YAML has the same members (see yaml.d).
///
///   {"format": "uim-translation-export", "version": 1, "createdAt", "tenant", "resources": {"projects": [{…}], …}}
module uim.platform.translation.persistence.mappers.exchange;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string exportFormatName = "uim-translation-export";

class JsonExchangeFormat : IExchangeFormat {
  DataFormat format() const {
    return DataFormat.json;
  }

  string encode(const ExchangeDocument d) {
    auto resources = Json.emptyObject;
    foreach (table; d.tables) {
      auto rows = Json.emptyArray;
      foreach (row; table.rows)
        rows ~= rowJson(row, table.columns);
      resources[table.resource] = rows;
    }
    return Json([
      "format": Json(exportFormatName), "version": Json(1), "createdAt": Json(isoTimeText(d.createdAt)), "tenant": Json(d.tenant),
      "resources": resources
    ]).toPrettyString;
  }

  ExchangeDocument decode(string text, string resource) @trusted {
    requireJsonDepth(text);
    Json j;
    try
      j = parseJsonString(text);
    catch (Exception)
      throw exchangeFormatError;
    if (!j.isObject || textField(j, "format") != exportFormatName || "resources" !in j || !j["resources"].isObject)
      throw exchangeFormatError;
    ExchangeDocument d;
    d.tenant = textField(j, "tenant");
    foreach (name, list; j["resources"].get!(Json[string])) {
      if (!exchangedResources.canFind(name) || list.type != Json.Type.array)
        throw exchangeFormatError;
      auto table = ExchangeTable(name);
      foreach (r; list.get!(Json[])) {
        if (!r.isObject)
          throw exchangeFormatError;
        table.rows ~= rowOf(r);
      }
      d.tables ~= table;
    }
    return d;
  }

  private static Json rowJson(const ExchangeRow row, const string[] columns) {
    auto j = Json.emptyObject;
    foreach (name; columns)
      j[name] = toJson(row.valueOf(name));
    return j;
  }

  private static ExchangeRow rowOf(Json j, bool nested = false) @trusted {
    ExchangeRow row;
    foreach (name, value; j.get!(Json[string]))
      row[name] = fromJson(value, nested);
    return row;
  }

  private static Json toJson(const ExchangeValue v) {
    final switch (v.kind) {
    case ValueKind.missing:
      return Json(null);
    case ValueKind.text:
      return Json(v.text);
    case ValueKind.number:
      return Json(v.text.to!long);
    case ValueKind.flag:
      return Json(v.text == "true");
    case ValueKind.list:
      return textsJson(v.list);
    case ValueKind.rows:
      return Json(v.rows.map!(r => rowJson(r, r.keys.sort.array)).array);
    }
  }

  private static ExchangeValue fromJson(Json v, bool nested) @trusted {
    switch (v.type) {
    case Json.Type.string:
      return ExchangeValue.of(v.get!string);
    case Json.Type.bool_:
      return ExchangeValue.of(v.get!bool);
    case Json.Type.array:
      auto list = v.get!(Json[]);
      if (list.length && list.all!(e => e.isObject)) {
        if (nested)
          throw exchangeFormatError;
        return ExchangeValue.of(list.map!(e => rowOf(e, true)).array);
      }
      return ExchangeValue.of(list.filter!(e => e.type == Json.Type.string).map!(e => e.get!string).array);
    case Json.Type.null_, Json.Type.undefined:
      return ExchangeValue.init;
    default:
      return ExchangeValue(ValueKind.number, v.toString);
    }
  }
}

/// The text is not an export of this program.
TranslationException exchangeFormatError() {
  return TranslationException.invalid("error.importFormat");
}
