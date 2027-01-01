module neko.services.auditlog.application.dtos.configchange;
import neko.services.auditlog;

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