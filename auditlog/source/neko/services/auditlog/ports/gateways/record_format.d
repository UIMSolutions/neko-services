/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: one text format for data import and export.
module neko.services.auditlog.ports.gateways.record_format;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IRecordFormat {
  string name(); /// "json", "yaml" or "csv"
  string mimeType();
  string write(Json[] records);
  /// Throws AuditValidationException if the text is not valid.
  Json[] read(string text);
}
