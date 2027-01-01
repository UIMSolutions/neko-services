module neko.services.auditlog.application.dtos.exportjob;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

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
