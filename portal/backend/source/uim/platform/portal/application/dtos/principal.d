/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The authenticated caller, with the rights of all assigned roles.
module uim.platform.portal.application.dtos.principal;

import std.algorithm : canFind;
import uim.platform.portal.domain;

@safe:

struct Principal {
  UserId id;
  string username;
  string displayName;
  string locale = "en";
  string[] roleNames;
  Right[] rights;

  bool authenticated() const pure nothrow {
    return !id.isNull;
  }

  bool can(Right r) const pure {
    return rights.canFind(r);
  }

  /// Throw ForbiddenException unless the right is granted.
  void require(Right r) const pure {
    if (!can(r))
      throw new ForbiddenException("missing right " ~ cast(string) r);
  }
}
