module neko.services.auditlog.application.dtos.exportjob;
import neko.services.auditlog;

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
