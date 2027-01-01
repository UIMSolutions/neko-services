/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.repositories.retention;

// import neko.services.auditlog.domain.entities.retention_policy;
// import neko.services.auditlog.ports.repositories.retention_policys;
// 
// 
import neko.services.auditlog;

mixin(ShowModule!());

@safe:
class RetentionPolicyRepository : TenantRepository!(RetentionPolicy, RetentionPolicyId), IRetentionPolicyRepository {
  this() {
    super();
  }

  this(ITenantStore!(RetentionPolicy, RetentionPolicyId) store) {
    super(store);
  }

  bool existsDefault(TenantId tenantId) {
    return findByTenant(tenantId).any!(p => p.isDefault && p.status == RetentionStatus.active);
  }

  RetentionPolicy findDefault(TenantId tenantId) {
    foreach (p; findByTenant(tenantId))
      if (p.isDefault && p.status == RetentionStatus.active)
        return p;
    return RetentionPolicy.init;
  }
}

///
unittest {
    assert(tenantRepositoryTest(new RetentionPolicyRepository()));
}
