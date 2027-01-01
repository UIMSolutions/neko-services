/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Bundle of all driving ports. Presentation adapters depend on this bundle only.
module neko.services.auditlog.ports.driving;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

struct AuditLogPorts {
  IWriteAuditLogUseCase writeAuditLog;
  IRetrieveAuditLogsUseCase retrieveAuditLogs;
  IBrowseAuditRecordsUseCase browseRecords;
  IWriteSecurityEventUseCase writeSecurityEvent;
  IWriteDataAccessLogUseCase writeDataAccessLog;
  IWriteConfigChangeUseCase writeConfigChange;
  IManageRetentionUseCase manageRetention;
  IEnforceRetentionUseCase enforceRetention;
  IManageAuditConfigUseCase manageAuditConfig;
  IManageExportsUseCase manageExports;
  IAuditStatisticsService statistics;

  IAuthenticateUseCase authenticate;
  IManageUsersUseCase manageUsers;
  IManageTenantsUseCase manageTenants;
  IBackupUseCase backup;
  ITransferUseCase transfer;
  IHealthUseCase health;

  /// The same ports, limited to what this caller may do in their own tenant.
  /// Adapters that serve requests must go through this.
  AuditLogPorts delegate(const Caller) @safe forCaller;
}
