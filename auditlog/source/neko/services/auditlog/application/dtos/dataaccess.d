module neko.services.auditlog.application.dtos.dataaccess;
import neko.service;
import neko.services.auditlog.domain;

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