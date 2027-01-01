/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.repositories.config_change_logs;

// 
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

mixin(ShowModule!());
/// Port for persisting configuration change log records.
@safe:
interface IConfigChangeLogRepository : ITenantRepository!(ConfigChangeLog, ConfigChangeLogId) {
  
  bool toId!existsByAuditLogId(TenantId tenantId, AuditLogId auditLogId);
  ConfigChangeLog toId!findByAuditLogId(TenantId tenantId, AuditLogId auditLogId);
  void toId!removeByAuditLogId(TenantId tenantId, AuditLogId auditLogId);
  
  size_t countByUser(TenantId tenantId, UserId changedBy);
  ConfigChangeLog[] findByUser(TenantId tenantId, UserId changedBy);
  void removeByUser(TenantId tenantId, UserId changedBy);
  
  size_t countByConfigType(TenantId tenantId, string configType);
  ConfigChangeLog[] findByConfigType(TenantId tenantId, string configType);
  void removeByConfigType(TenantId tenantId, string configType);
  
  size_t countByTimeRange(TenantId tenantId, long timeFrom, long timeTo);
  ConfigChangeLog[] findByTimeRange(TenantId tenantId, long timeFrom, long timeTo);
  void removeByTimeRange(TenantId tenantId, long timeFrom, long timeTo);

  void removeOlderThan(TenantId tenantId, long timestamp);
}
