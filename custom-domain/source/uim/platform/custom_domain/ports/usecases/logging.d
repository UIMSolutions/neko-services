/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port of the audit log.
module uim.platform.custom_domain.ports.usecases.logging;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IAuditLog {
  /// All entries of the tenant (newest first).
  LogEntry[] list(TenantId t);
  LogEntry get(TenantId t, LogEntryId id);
  /// Remove the entries older than the retention; returns the count.
  PurgeResult purge(TenantId t, UserId actor);
}
