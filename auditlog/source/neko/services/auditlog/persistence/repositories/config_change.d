/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.repositories.config_change;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

mixin(ShowModule!());

@safe:
class ConfigChangeLogRepository : TenantRepository!(ConfigChangeLog, ConfigChangeLogId), IConfigChangeLogRepository {
  this() {
    super();
  }

  this(ITenantStore!(ConfigChangeLog, ConfigChangeLogId) store) {
    super(store);
  }


  bool existsByAuditLogId(TenantId tenantId, AuditLogId auditLogId) {
    return findByTenant(tenantId).any!(e => e.auditLogId == auditLogId);
  }

  ConfigChangeLog findByAuditLogId(TenantId tenantId, AuditLogId auditLogId) {
    foreach (e; findByTenant(tenantId))
      if (e.auditLogId == auditLogId)
        return e;
    return ConfigChangeLog.init;
  }

  void removeByAuditLogId(TenantId tenantId, AuditLogId auditLogId) {
    if (existsByAuditLogId(tenantId, auditLogId)) {
      remove(findByAuditLogId(tenantId, auditLogId));
    }
  }

  size_t countByUser(TenantId tenantId, UserId changedBy) {
    return findByUser(tenantId, changedBy).length;
  }
  ConfigChangeLog[] filterByUser(ConfigChangeLog[] logs, UserId changedBy) {
    return logs.filter!(e => e.changedBy == changedBy).array;
  }
  ConfigChangeLog[] findByUser(TenantId tenantId, UserId changedBy) {
    return findByTenant(tenantId).filter!(e => e.changedBy == changedBy).array;
  }
  void removeByUser(TenantId tenantId, UserId changedBy) {
    findByUser(tenantId, changedBy).each!(e => remove(e));
  }

  size_t countByConfigType(TenantId tenantId, string configType) {
    return findByConfigType(tenantId, configType).length;
  }
  ConfigChangeLog[] filterByConfigType(ConfigChangeLog[] logs, string configType) {
    return logs.filter!(e => e.configType == configType).array;
  }
  ConfigChangeLog[] findByConfigType(TenantId tenantId, string configType) {
    return findByTenant(tenantId).filter!(e => e.configType == configType).array;
  }
  void removeByConfigType(TenantId tenantId, string configType) {
    findByConfigType(tenantId, configType).each!(e => remove(e));
  }

  size_t countByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    return findByTimeRange(tenantId, timeFrom, timeTo).length;
  }
  ConfigChangeLog[] filterByTimeRange(ConfigChangeLog[] logs, long timeFrom, long timeTo) {
    return logs.filter!(e => e.timestamp >= timeFrom && e.timestamp <= timeTo).array;
  }
  ConfigChangeLog[] findByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    return findByTenant(tenantId).filter!(e => e.timestamp >= timeFrom && e.timestamp <= timeTo)
      .array;
  }
  void removeByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    findByTimeRange(tenantId, timeFrom, timeTo).each!(e => remove(e));
  }

  void removeOlderThan(TenantId tenantId, long beforeTimestamp) {
    if (auto indexed = cast(ITimeQueryStore!ConfigChangeLog) _store) {
      indexed.removeOlderThan(tenantId, beforeTimestamp);
      return;
    }
    findByTenant(tenantId).filter!(e => e.timestamp < beforeTimestamp)
      .each!(e => remove(e));
  }
}

///
unittest {
    assert(tenantRepositoryTest(new ConfigChangeLogRepository()));
}
