module neko.services.auditlog.application.dtos.retentionpolicy;
import neko.service;
import neko.services.auditlog.domain;

mixin(ShowModule!());

@safe:
struct CreateRetentionPolicyRequest {
  TenantId tenantId;
  string name;
  string description;
  int retentionDays;
  AuditCategory[] categories;
  bool isDefault;
}

struct UpdateRetentionPolicyRequest {
  TenantId tenantId;
  RetentionPolicyId retentionPolicyId;
  string name;
  string description;
  int retentionDays;
  AuditCategory[] categories;
  RetentionStatus status;
}