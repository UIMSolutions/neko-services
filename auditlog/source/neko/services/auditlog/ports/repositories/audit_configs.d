/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.repositories.audit_configs;

// import neko.services.auditlog.domain.entities.audit_config;
import neko.services.auditlog;

mixin(ShowModule!());
/// Port for persisting tenant-level audit configurations.
@safe:
interface IAuditConfigRepository : ITenantRepository!(AuditConfig, AuditConfigId) {
  AuditConfig getByTenant(TenantId tenantId);
}
