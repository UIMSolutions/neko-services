module neko.services.auditlog.application.dtos.configchange;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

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