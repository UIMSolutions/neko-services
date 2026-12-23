/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A role bundles rights; users get rights through their roles.
module uim.platform.portal.domain.entities.role;

import std.algorithm : canFind, remove, sort;
import uim.platform.portal.domain.types;
import uim.platform.portal.domain.enumerations;

@safe:

struct Role {
  RoleId id;
  string name;
  string description;
  Right[] rights;
  /// System roles (the administrator role) cannot be deleted or lose rights.
  bool system;
  long createdAt;
  long updatedAt;

  bool has(Right r) const pure {
    return rights.canFind(r);
  }

  /// Replace the rights; duplicates are dropped and the order is normalized.
  void setRights(const Right[] newRights) pure {
    Right[] result;
    foreach (r; allRights)
      if (newRights.canFind(r))
        result ~= r;
    rights = result;
  }
}

///
unittest {
  Role r;
  r.setRights([Right.usersRead, Right.sitesRead, Right.sitesRead]);
  assert(r.rights == [Right.sitesRead, Right.usersRead]);
  assert(r.has(Right.sitesRead) && !r.has(Right.sitesWrite));
}
