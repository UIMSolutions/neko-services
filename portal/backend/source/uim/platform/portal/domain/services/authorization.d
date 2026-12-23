/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Rights of a user, derived from the roles.
module uim.platform.portal.domain.services.authorization;

import std.algorithm : canFind;
import uim.platform.portal.domain.types;
import uim.platform.portal.domain.enumerations;
import uim.platform.portal.domain.entities;

@safe:

/// The union of the rights of the roles in `assigned`, in declaration order.
Right[] effectiveRights(const Role[] roles, const RoleId[] assigned) pure {
  bool[Right] granted;
  foreach (role; roles)
    if (assigned.canFind(role.id))
      foreach (r; role.rights)
        granted[r] = true;
  Right[] result;
  foreach (r; allRights)
    if (r in granted)
      result ~= r;
  return result;
}

/// True if removing/changing roles would leave no active user holding
/// `rolesWrite` and `usersWrite` (the portal would become unmanageable).
bool keepsAnAdministrator(const User[] users, const Role[] roles) pure {
  foreach (u; users) {
    if (!u.active)
      continue;
    auto rights = effectiveRights(roles, u.roleIds);
    if (rights.canFind(Right.rolesWrite) && rights.canFind(Right.usersWrite))
      return true;
  }
  return false;
}

///
unittest {
  auto viewer = Role(RoleId("viewer"), "Viewer", "", [Right.sitesRead]);
  auto editor = Role(RoleId("editor"), "Editor", "", [Right.sitesRead, Right.sitesWrite]);
  auto r = effectiveRights([viewer, editor], [RoleId("viewer"), RoleId("editor")]);
  assert(r == [Right.sitesRead, Right.sitesWrite]);
  assert(effectiveRights([viewer], []).length == 0);

  auto admin = Role(RoleId("admin"), "Admin", "", allRights.dup);
  auto jane = User(UserId("1"), "jane");
  jane.roleIds = [RoleId("admin")];
  assert(keepsAnAdministrator([jane], [admin]));
  jane.active = false;
  assert(!keepsAnAdministrator([jane], [admin]));
}
