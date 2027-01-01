/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.usecases.manage_retention;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

mixin(ShowModule!());

@safe:

/// Driving port: CRUD for retention policies.
interface IManageRetentionUseCase {
  UsecaseResult createPolicy(CreateRetentionPolicyRequest req);
  bool existsPolicy(TenantId tenantId, RetentionPolicyId policyId);
  RetentionPolicy getPolicy(TenantId tenantId, RetentionPolicyId policyId);
  RetentionPolicy[] listPolicies(TenantId tenantId);
  UsecaseResult updatePolicy(UpdateRetentionPolicyRequest req);
  UsecaseResult deletePolicy(TenantId tenantId, RetentionPolicyId policyId);
}
