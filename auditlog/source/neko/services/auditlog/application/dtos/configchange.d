module neko.services.auditlog.application.dtos.configchange;
import neko.service;
import neko.services.auditlog.domain;

mixin(ShowModule!());

@safe:
struct WriteConfigChangeLogRequest {
  TenantId tenantId;
  UserId changedBy;
  string configType;
  string configObjectId;
  AuditAttribute[] changes;
  string reason;
}