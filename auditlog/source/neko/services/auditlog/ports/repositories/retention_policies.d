/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.repositories.retention_policies;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

mixin(ShowModule!());
/// Port for persisting retention policies.
@safe:
interface IRetentionPolicyRepository : ITenantRepository!(RetentionPolicy, RetentionPolicyId) {
  bool existsDefault(TenantId tenantId);
  RetentionPolicy findDefault(TenantId tenantId);
}
