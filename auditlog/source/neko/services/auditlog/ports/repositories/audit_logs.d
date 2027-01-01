/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.repositories.audit_logs;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

mixin(ShowModule!());
/// Port for persisting and querying audit log entries.
@safe:
interface IAuditLogRepository : ITenantRepository!(AuditLogEntry, AuditLogId) {

  AuditLogEntry[] findByCategory(TenantId tenantId, AuditCategory category);
  AuditLogEntry[] findByTimeRange(TenantId tenantId, long timeFrom, long timeTo);
  AuditLogEntry[] findByUser(TenantId tenantId, UserId userId);
  AuditLogEntry[] findByService(TenantId tenantId, ServiceId serviceId);
  AuditLogEntry[] findByCorrelation(TenantId tenantId, string correlationId);
  AuditLogEntry[] search(TenantId tenantId, AuditCategory[] categories,
      long timeFrom, long timeTo, int limit, int offset);

  void removeOlderThan(TenantId tenantId, long beforeTimestamp);
}
