module neko.services.auditlog.application.dtos.auditlog;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

mixin(ShowModule!());

@safe:

struct CreateAuditConfigRequest {
  TenantId tenantId;
  string name;
  bool logDataAccess;
  bool logDataModification;
  bool logSecurityEvents;
  bool logConfigurationChanges;
  bool enableDataMasking;
  string[] maskedFields;
  string[] excludedServices;
  AuditSeverity minimumSeverity;
  int rateLimitPerSecond;
}

struct UpdateAuditConfigRequest {
  AuditConfigId id;
  TenantId tenantId;
  string name;
  ConfigStatus status;
  bool logDataAccess;
  bool logDataModification;
  bool logSecurityEvents;
  bool logConfigurationChanges;
  bool enableDataMasking;
  string[] maskedFields;
  string[] excludedServices;
  AuditSeverity minimumSeverity;
  int rateLimitPerSecond;
}