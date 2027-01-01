/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.services.audit_filter_service;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

mixin(ShowModule!());
/// Domain service — provides search and filtering over audit logs.
@safe:
class AuditFilterService {
  protected IAuditLogRepository repo;

  this(IAuditLogRepository repo) {
    this.repo = repo;
  }

  /// Paginated search with optional category and time filters.
  AuditLogEntry[] search(TenantId tenantId, AuditCategory[] categories,
      long timeFrom, long timeTo, int limit, int offset) {
    return repo.search(tenantId, categories, timeFrom, timeTo, limit, offset);
  }

  /// Find all entries linked by a correlation id.
  AuditLogEntry[] findCorrelated(TenantId tenantId, string correlationId) {
    return repo.findByCorrelation(tenantId, correlationId);
  }

  /// Count total entries for a tenant.
  size_t countForTenant(TenantId tenantId) {
    return repo.countByTenant(tenantId);
  }
}
