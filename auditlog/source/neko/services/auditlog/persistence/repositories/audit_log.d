/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.repositories.audit_log;



// 
// import std.algorithm : filter, sort;
// 
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

mixin(ShowModule!());

@safe:
class AuditLogRepository : TenantRepository!(AuditLogEntry, AuditLogId), IAuditLogRepository {
  this() {
    super();
  }

  this(ITenantStore!(AuditLogEntry, AuditLogId) store) {
    super(store);
  }


  // #region ByCategory
  size_t countByCategory(TenantId tenantId, AuditCategory category) {
    return findByCategory(tenantId, category).length;
  }

  AuditLogEntry[] filterByCategory(AuditLogEntry[] entries, AuditCategory category) {
    return entries.filter!(e => e.category == category).array;
  }

  AuditLogEntry[] findByCategory(TenantId tenantId, AuditCategory category) {
    return findByTenant(tenantId).filter!(e => e.category == category).array;
  }

  void removeByCategory(TenantId tenantId, AuditCategory category) {
    findByCategory(tenantId, category).each!(e => remove(e));
  }
  // #endregion ByCategory

  // #region ByTimeRange
  size_t countByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    return findByTimeRange(tenantId, timeFrom, timeTo).length;
  }

  AuditLogEntry[] filterByTimeRange(AuditLogEntry[] entries, long timeFrom, long timeTo) {
    return entries.filter!(e => e.timestamp >= timeFrom && e.timestamp <= timeTo).array;
  }

  AuditLogEntry[] findByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    return findByTenant(tenantId).filter!(e => e.timestamp >= timeFrom && e.timestamp <= timeTo)
      .array;
  }

  void removeByTimeRange(TenantId tenantId, long timeFrom, long timeTo) {
    findByTimeRange(tenantId, timeFrom, timeTo).each!(e => remove(e));
  }
  // #region ByTimeRange

  // #region ByUser
  size_t countByUser(TenantId tenantId, UserId userId) {
    return findByUser(tenantId, userId).length;
  }

  AuditLogEntry[] filterByUser(AuditLogEntry[] entries, UserId userId) {
    return entries.filter!(e => e.userId == userId).array;
  }

  AuditLogEntry[] findByUser(TenantId tenantId, UserId userId) {
    return findByTenant(tenantId).filter!(e => e.userId == userId).array;
  }

  void removeByUser(TenantId tenantId, UserId userId) {
    findByUser(tenantId, userId).each!(e => remove(e));
  }
  // #endregion ByUser

  // #region ByService
  size_t countByService(TenantId tenantId, ServiceId serviceId) {
    return findByService(tenantId, serviceId).length;
  }

  AuditLogEntry[] filterByService(AuditLogEntry[] entries, ServiceId serviceId) {
    return entries.filter!(e => e.serviceId == serviceId).array;
  }

  AuditLogEntry[] findByService(TenantId tenantId, ServiceId serviceId) {
    return findByTenant(tenantId).filter!(e => e.serviceId == serviceId).array;
  }

  void removeByService(TenantId tenantId, ServiceId serviceId) {
    findByService(tenantId, serviceId).each!(e => remove(e));
  }
  // #endregion ByService

  // #region ByCorrelation
  size_t countByCorrelation(TenantId tenantId, string correlationId) {
    return findByCorrelation(tenantId, correlationId).length;
  }

  AuditLogEntry[] filterByCorrelation(AuditLogEntry[] entries, string correlationId) {
    return entries.filter!(e => e.correlationId == correlationId).array;
  }

  AuditLogEntry[] findByCorrelation(TenantId tenantId, string correlationId) {
    return findByTenant(tenantId).filter!(e => e.correlationId == correlationId).array;
  }

  void removeByCorrelation(TenantId tenantId, string correlationId) {
    findByCorrelation(tenantId, correlationId).each!(e => remove(e));
  }
  // #endregion ByCorrelation

  AuditLogEntry[] search(TenantId tenantId, AuditCategory[] categories,
    long timeFrom, long timeTo, int limit, int offset) {
    if (limit <= 0 || offset < 0)
      return null;
    if (auto indexed = cast(ITimeQueryStore!AuditLogEntry) _store)
      return indexed.query(tenantId, DocumentQuery(timeFrom, timeTo,
          categories.map!(c => c.to!string).array, offset, limit));
    auto filtered = findByTenant(tenantId)
      .filter!((e) {
        if (timeFrom > 0 && e.timestamp < timeFrom)
          return false;
        if (timeTo > 0 && e.timestamp > timeTo)
          return false;
        if (categories.length > 0) {
          bool found = false;
          foreach (c; categories)
            if (e.category == c) {
              found = true;
              break;
            }
          if (!found)
            return false;
        }
        return true;
      })
      .array;

    // Sort by timestamp descending
    filtered.sort!((a, b) => a.timestamp > b.timestamp);

    // Apply pagination
    if (offset >= filtered.length)
      return null;
    auto end = cast(long) offset + limit;
    if (end > filtered.length)
      end = filtered.length;
    return filtered[offset .. cast(size_t) end];
  }

  void removeOlderThan(TenantId tenantId, long beforeTimestamp) {
    if (auto indexed = cast(ITimeQueryStore!AuditLogEntry) _store) {
      indexed.removeOlderThan(tenantId, beforeTimestamp);
      return;
    }
    findByTenant(tenantId).filter!(e => e.timestamp < beforeTimestamp)
      .each!(e => remove(e));
  }
}

///
unittest {
    assert(tenantRepositoryTest(new AuditLogRepository()));
}
