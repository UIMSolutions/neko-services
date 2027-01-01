/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.usecases.manage_audit_config;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

mixin(ShowModule!());

@safe:

/// Driving port: tenant audit configuration.
interface IManageAuditConfigUseCase {
  UsecaseResult createAuditConfig(CreateAuditConfigRequest req);
  bool existsAuditConfig(TenantId tenantId);
  AuditConfig getAuditConfig(TenantId tenantId);
  AuditConfig[] listAuditConfigs(TenantId tenantId);
  UsecaseResult updateAuditConfig(UpdateAuditConfigRequest req);
  UsecaseResult deleteAuditConfig(TenantId tenantId, AuditConfigId id);
}
