/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.application.usecases.manage_users;

import std.algorithm : any, canFind, sort;
import std.string : strip, toLower;
import uim.platform.portal.domain;
import uim.platform.portal.ports;
import uim.platform.portal.application.dtos;

@safe:

class ManageUsers : IManageUsers {
  private PortalRepositories repos;
  private IPasswordHasher hasher;

  this(PortalRepositories repos, IPasswordHasher hasher) {
    this.repos = repos;
    this.hasher = hasher;
  }

  User[] list(in Principal who) {
    who.require(Right.usersRead);
    auto result = repos.users.all;
    result.sort!((a, b) => a.username < b.username);
    return result;
  }

  User get(in Principal who, UserId id) {
    who.require(Right.usersRead);
    return load(id);
  }

  User create(in Principal who, UserInput input) {
    who.require(Right.usersWrite);
    validate(input.password.length > 0, "a password is required", "error.passwordRequired");
    User u;
    u.id = UserId(newId());
    u.createdAt = u.updatedAt = nowStdTime;
    apply(who, u, input);
    repos.users.save(u);
    return u;
  }

  User update(in Principal who, UserId id, UserInput input) {
    who.require(Right.usersWrite);
    auto u = load(id);
    apply(who, u, input);
    u.updatedAt = nowStdTime;
    ensureAdminRemains(u);
    repos.users.save(u);
    return u;
  }

  void remove(in Principal who, UserId id) {
    who.require(Right.usersWrite);
    validate(id != who.id, "you cannot delete your own account", "error.deleteSelf");
    auto u = load(id);
    u.active = false;
    ensureAdminRemains(u);
    repos.users.remove(id);
  }

  User updateProfile(in Principal who, ProfileInput input) {
    auto u = load(who.id);
    u.displayName = input.displayName.strip;
    u.email = input.email.strip;
    validateEmail(u.email);
    if (input.locale.length) {
      Locale l;
      validate(tryParseLocale(input.locale, l), "unsupported language", "error.locale");
      u.locale = cast(string) l;
    }
    if (input.newPassword.length || input.currentPassword.length) {
      validate(hasher.verify(input.currentPassword, u.passwordHash), "the current password is wrong", "error.currentPassword");
      setPassword(u, input.newPassword);
    }
    u.updatedAt = nowStdTime;
    repos.users.save(u);
    return u;
  }

  private User load(UserId id) {
    User u;
    if (!repos.users.tryGet(id, u))
      throw new NotFoundException("user " ~ id.value ~ " not found");
    return u;
  }

  private void apply(in Principal who, ref User u, UserInput input) {
    u.username = input.username.strip.toLower;
    u.displayName = input.displayName.strip;
    u.email = input.email.strip;
    validate(isValidUsername(u.username), "user name must be 3–32 lower-case letters, digits, '.', '_' or '-'", "error.username");
    validateEmail(u.email);
    Locale l;
    validate(tryParseLocale(input.locale, l), "unsupported language", "error.locale");
    u.locale = cast(string) l;
    u.active = input.active;

    auto roles = repos.roles.all;
    foreach (rid; input.roleIds) {
      validate(roles.any!(r => r.id == rid), "unknown role " ~ rid.value, "error.unknownRole");
      // Only roles whose rights the caller holds may be handed out (privilege escalation)
      if (!u.roleIds.canFind(rid))
        foreach (r; roles)
          if (r.id == rid)
            foreach (right; r.rights)
              if (!who.can(right))
                throw new ForbiddenException("you cannot assign role " ~ r.name ~ " without holding " ~ cast(string) right);
    }
    u.roleIds = input.roleIds.dup;

    if (input.password.length)
      setPassword(u, input.password);

    auto id = u.id;
    auto name = u.username;
    if (repos.users.all.any!(o => o.username == name && o.id != id))
      throw new ConflictException("user name '" ~ name ~ "' is already used", "error.usernameTaken");
  }

  private void setPassword(ref User u, string password) {
    validate(isStrongPassword(password), "password needs at least 10 characters with a letter and a digit", "error.weakPassword");
    u.passwordHash = hasher.hash(password);
  }

  private void ensureAdminRemains(User changed) {
    auto users = repos.users.all;
    foreach (ref o; users)
      if (o.id == changed.id)
        o = changed;
    validate(keepsAnAdministrator(users, repos.roles.all),
      "no active user would be left who can manage roles and users", "error.lastAdmin");
  }
}

private void validateEmail(string email) {
  if (email.length == 0)
    return;
  validate(email.canFind('@') && email.length <= 254 && !email.canFind(' '), "invalid e-mail address", "error.email");
}
