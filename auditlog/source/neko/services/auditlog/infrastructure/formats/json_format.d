/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.formats.json_format;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

class JsonRecordFormat : IRecordFormat {
  string name() {
    return "json";
  }

  string mimeType() {
    return "application/json";
  }

  string write(Json[] records) {
    return Json(records).toPrettyString;
  }

  Json[] read(string text) {
    Json json;
    try
      json = parseJsonString(text);
    catch (Exception e)
      throw new AuditValidationException("This is not valid JSON: " ~ e.msg);
    if (json.type != Json.Type.array)
      throw new AuditValidationException("The JSON must be a list of records");
    return json.get!(Json[]);
  }
}
