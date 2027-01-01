/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.dtos.operations;

import neko.service;
import neko.services.auditlog.domain;

@safe:

struct RestoreReport {
  string sourceTenant;
  string createdAt;
  size_t[string] restored; /// records per collection
}

struct ExportedFile {
  string fileName;
  string mimeType;
  string content;
  size_t records;
}

struct ImportReport {
  size_t total;
  size_t imported;
  size_t skipped; /// the id exists already
  string[] errors; /// with errors, nothing is imported
  bool dryRun;
}

struct ComponentHealth {
  string name;
  string status; /// "UP" or "DOWN"
  string detail;
}

struct HealthReport {
  string status; /// "UP", "DOWN" or "DRAINING"
  string version_;
  long uptimeSeconds;
  ComponentHealth[] components;

  bool isReady() const {
    return status == "UP";
  }
}
