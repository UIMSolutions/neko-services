/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: raw records for backup, restore, import and export.
module neko.services.auditlog.ports.repositories.record_archive;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IRecordArchive {
  Json[] read(TenantId tenantId, string collection, long from = 0, long to = 0);

  /// Checks a record from outside and returns it in the stored layout, owned by the tenant.
  /// Throws AuditValidationException if it is not usable.
  Json normalize(TenantId tenantId, string collection, Json record);

  /// Adds normalized records. Existing ids stay untouched; returns how many were added.
  size_t append(TenantId tenantId, string collection, Json[] records);

  /// True if a record with this id exists.
  bool has(TenantId tenantId, string collection, string id);

  /// Replaces the named collections with normalized records.
  void replaceAll(TenantId tenantId, Json[][string] collections);
}
