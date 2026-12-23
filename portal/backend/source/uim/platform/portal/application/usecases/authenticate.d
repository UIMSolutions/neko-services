/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.application.usecases.authenticate;

import std.algorithm : canFind, filter, map;
import std.array : array;
import std.string : strip, toLower;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application.dtos;

@safe:

class AuthenticateUser : IAuthenticate {
  private PortalRepositories repos;
  private IPasswordHasher hasher;

  this(PortalRepositories repos, IPasswordHasher hasher) {
    this.repos = repos;
    this.hasher = hasher;
  }

  Principal login(string username, string password) {
    auto name = username.strip.toLower;
    foreach (u; repos.users.all) {
      if (u.username != name)
        continue;
      if (!u.active || !hasher.verify(password, u.passwordHash))
        break;
      u.lastLoginAt = nowStdTime;
      repos.users.save(u);
      return toPrincipal(u);
    }
    // Same message for unknown user and wrong password
    throw new UnauthorizedException("invalid user name or password");
  }

  Principal principalOf(UserId id) {
    User u;
    if (!repos.users.tryGet(id, u) || !u.active)
      throw new UnauthorizedException("user is unknown or inactive");
    return toPrincipal(u);
  }

  private Principal toPrincipal(const User u) {
    auto roles = repos.roles.all;
    Principal p;
    p.id = u.id;
    p.username = u.username;
    p.displayName = u.displayName.length ? u.displayName : u.username;
    p.locale = u.locale;
    p.roleNames = roles.filter!(r => u.roleIds.canFind(r.id)).map!(r => r.name).array;
    p.rights = effectiveRights(roles, u.roleIds);
    return p;
  }
}
