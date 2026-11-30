/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.roles;
// import neko.services.portal.domain.entities.role;
// import neko.services.portal.domain.types;

import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — role persistence.
interface IRoleRepository : ITeanantRepository!(Role, RoleId) {

  bool existsByName(TenantId tenantId, string name);
  Role findByName(TenantId tenantId, string name);
  void removeByName(TenantId tenantId, string name);

  size_t countByUser(UserId userId);
  Role[] findByUser(UserId userId);
  void removeByUser(UserId userId);

}
