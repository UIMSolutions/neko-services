module neko.services.auditlog.application.dtos.exportjob;
import neko.service;
import neko.services.auditlog.domain;

mixin(ShowModule!());

@safe:
struct CreateExportJobRequest {
  TenantId tenantId;
  UserId requestedBy;
  ExportFormat format_;
  AuditCategory[] categories;
  long timeFrom;
  long timeTo;
}
