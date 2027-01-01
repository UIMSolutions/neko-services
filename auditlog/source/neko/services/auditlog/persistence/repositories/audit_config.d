/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.repositories.audit_config;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

mixin(ShowModule!());

@safe:
class AuditConfigRepository : TenantRepository!(AuditConfig, AuditConfigId), IAuditConfigRepository {
  this() {
    super();
  }

  this(ITenantStore!(AuditConfig, AuditConfigId) store) {
    super(store);
  }

  // override AuditConfig[] findBy(size_t offset = 0, size_t limit = 0) {
  //   return limit == 0 
  //     ? store.byKeyValue.map!(kv => getByTenant(kv.key)).array.skip(offset)
  //     : store.byKeyValue.map!(kv => getByTenant(kv.key)).array.skip(offset).take(limit);
  // }

  AuditConfig getByTenant(TenantId tenantId) {
    auto configs = findByTenant(tenantId);
    if (configs.length > 0)
      return configs[0];

    return AuditConfig.init;
  }
}

///
unittest {
    assert(tenantRepositoryTest(new AuditConfigRepository()));
}
