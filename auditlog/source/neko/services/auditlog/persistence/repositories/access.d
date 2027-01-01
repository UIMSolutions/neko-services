/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.repositories.access;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

class AuditUserRepository : TenantRepository!(AuditUser, AuditUserId), IAuditUserRepository {
  this(ITenantStore!(AuditUser, AuditUserId) store) {
    super(store);
  }

  AuditUser findByUserName(TenantId tenantId, string userName) {
    auto wanted = userName.strip.toLower;
    foreach (u; findByTenant(tenantId))
      if (u.userName.toLower == wanted)
        return u;
    return AuditUser.init;
  }
}

class AuditRoleRepository : TenantRepository!(AuditRole, AuditRoleId), IAuditRoleRepository {
  this(ITenantStore!(AuditRole, AuditRoleId) store) {
    super(store);
  }
}

class AuditSessionRepository : TenantRepository!(AuditSession, AuditSessionId), IAuditSessionRepository {
  this(ITenantStore!(AuditSession, AuditSessionId) store) {
    super(store);
  }
}

class AuditTenantRepository : IAuditTenantRepository {
  protected IDocumentStorage storage;
  private alias Mapper = FieldMapper!AuditTenant;

  this(IDocumentStorage storage) {
    this.storage = storage;
  }

  AuditTenant[] all() {
    auto list = storage.query(systemTenant, AuditCollections.tenants).map!(d => Mapper.fromRecord(d.content)).array;
    list.sort!((a, b) => a.id.idText < b.id.idText);
    return list;
  }

  AuditTenant get(string key) {
    StoredDocument d;
    return storage.get(systemTenant, AuditCollections.tenants, key, d) ? Mapper.fromRecord(d.content) : AuditTenant.init;
  }

  void save(AuditTenant tenant) {
    storage.put(systemTenant, AuditCollections.tenants, [toDocument!(AuditTenant, Mapper)(tenant)]);
  }
}
