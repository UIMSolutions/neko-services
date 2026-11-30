/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.roles;
// import neko.services.portal.domain.entities.role;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.roles;
// import std.algorithm : canFind;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class RoleRepository : TenantRepository!(Role, RoleId), IRoleRepository {

  bool existsByName(TenantId tenantId, string name) {
    return findByTenant(tenantId).any!(r => r.name == name);
  }

  Role findByName(TenantId tenantId, string name) {
    foreach (r; findByTenant(tenantId))
      if (r.name == name)
        return r;
    return Role.init;
  }

  void removeByName(TenantId tenantId, string name) {
    foreach (r; findByTenant(tenantId))
      if (r.name == name) {
        store.remove(r.id);
        return;
      }
  }

  size_t countByUser(UserId userId) {
    return findByUser(userId).length;
  }

  Role[] findByUser(UserId userId) {
    Role[] result;
    foreach (r; findByTenant(tenantId))
      if (r.userIds.canFind(userId))
        result ~= r;
    return result;
  }

  void removeByUser(UserId userId) {
    foreach (r; findByTenant(tenantId))
      if (r.userIds.canFind(userId))
        store.remove(r.id);
  }

}
