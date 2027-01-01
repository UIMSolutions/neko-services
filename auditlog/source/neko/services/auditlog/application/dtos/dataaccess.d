module neko.services.auditlog.application.dtos.dataaccess;
import neko.services.auditlog;

mixin(ShowModule!());

@safe:
struct WriteDataAccessLogRequest {
  TenantId tenantId;
  
  UserId accessedBy;
  string dataSubject;
  string dataObjectType;
  string dataObjectId;
  string[] accessedFields;
  string purpose;
  string channel;
}