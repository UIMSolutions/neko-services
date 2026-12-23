/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.application.usecases.manage_roles;

import std.algorithm : any, canFind, sort;
import std.string : strip;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application.dtos;

@safe:

class ManageRoles : IManageRoles {
  private PortalRepositories repos;

  this(PortalRepositories repos) {
    this.repos = repos;
  }

  Role[] list(in Principal who) {
    who.require(Right.rolesRead);
    auto result = repos.roles.all;
    result.sort!((a, b) => a.system != b.system ? a.system : a.name < b.name);
    return result;
  }

  Role get(in Principal who, RoleId id) {
    who.require(Right.rolesRead);
    return load(id);
  }

  Role create(in Principal who, RoleInput input) {
    who.require(Right.rolesWrite);
    Role r;
    r.id = RoleId(newId());
    r.createdAt = r.updatedAt = nowStdTime;
    apply(who, r, input);
    repos.roles.save(r);
    return r;
  }

  Role update(in Principal who, RoleId id, RoleInput input) {
    who.require(Right.rolesWrite);
    auto r = load(id);
    if (r.system)
      input.rights = allRights.dup; // the administrator role always keeps every right
    apply(who, r, input);
    r.updatedAt = nowStdTime;
    // Never lock everybody out
    auto roles = repos.roles.all;
    foreach (ref o; roles)
      if (o.id == r.id)
        o = r;
    validate(keepsAnAdministrator(repos.users.all, roles),
      "no active user would be left who can manage roles and users", "error.lastAdmin");
    repos.roles.save(r);
    return r;
  }

  void remove(in Principal who, RoleId id) {
    who.require(Right.rolesWrite);
    auto r = load(id);
    validate(!r.system, "system roles cannot be deleted", "error.systemRole");
    validate(!repos.users.all.any!(u => u.roleIds.canFind(id)),
      "the role is still assigned to users", "error.roleInUse");
    repos.roles.remove(id);
  }

  private Role load(RoleId id) {
    Role r;
    if (!repos.roles.tryGet(id, r))
      throw new NotFoundException("role " ~ id.value ~ " not found");
    return r;
  }

  private void apply(in Principal who, ref Role r, RoleInput input) {
    r.name = input.name.strip;
    r.description = input.description.strip;
    validate(r.name.length > 0 && r.name.length <= 60, "name is required (max. 60 characters)", "error.nameRequired");
    // Nobody may grant rights they do not hold themselves (privilege escalation)
    foreach (right; input.rights)
      if (!r.has(right) && !who.can(right))
        throw new ForbiddenException("you cannot grant " ~ cast(string) right ~ " without holding it");
    r.setRights(input.rights);
    auto id = r.id;
    auto name = r.name;
    if (repos.roles.all.any!(o => o.name == name && o.id != id))
      throw new ConflictException("role name '" ~ name ~ "' is already used", "error.nameTaken");
  }
}
