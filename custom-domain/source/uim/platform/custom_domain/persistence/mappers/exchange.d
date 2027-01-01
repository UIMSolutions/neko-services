/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Exports as JSON. YAML has the same members (see yaml.d).
///
///   {"format": "uim-custom-domain-export", "version": 1, "createdAt", "tenant", "resources": {"domains": [{…}], …}}
module uim.platform.custom_domain.persistence.mappers.exchange;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum string exportFormatName = "uim-custom-domain-export";

class JsonExchangeFormat : IExchangeFormat {
  DataFormat format() const {
    return DataFormat.json;
  }

  string encode(const ExchangeDocument d) {
    auto resources = Json.emptyObject;
    foreach (table; d.tables) {
      auto rows = Json.emptyArray;
      foreach (row; table.rows) {
        auto j = Json.emptyObject;
        foreach (name; table.columns)
          j[name] = toJson(row.valueOf(name));
        rows ~= j;
      }
      resources[table.resource] = rows;
    }
    return Json([
      "format": Json(exportFormatName), "version": Json(1), "createdAt": Json(isoTimeText(d.createdAt)), "tenant": Json(d.tenant),
      "resources": resources
    ]).toPrettyString;
  }

  ExchangeDocument decode(string text, string resource) @trusted {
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
        ExchangeRow row;
        foreach (key, value; r.get!(Json[string]))
          row[key] = fromJson(value);
        table.rows ~= row;
      }
      d.tables ~= table;
    }
    return d;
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
    }
  }

  private static ExchangeValue fromJson(Json v) @trusted {
    switch (v.type) {
    case Json.Type.string:
      return ExchangeValue.of(v.get!string);
    case Json.Type.bool_:
      return ExchangeValue.of(v.get!bool);
    case Json.Type.array:
      return ExchangeValue.of(v.get!(Json[]).filter!(e => e.type == Json.Type.string).map!(e => e.get!string).array);
    case Json.Type.null_, Json.Type.undefined:
      return ExchangeValue.init;
    default:
      return ExchangeValue(ValueKind.number, v.toString);
    }
  }
}

/// The text is not an export of this program.
CustomDomainException exchangeFormatError() {
  return CustomDomainException.invalid("error.importFormat");
}
