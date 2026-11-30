/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.application.usecases.users;

import std.algorithm : map;
import std.array : array;
import std.string : strip;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports;

@safe:

/// Administration of users of the caller's tenant (scope Admin).
class UserManagementService : IUserManagementUseCase {
  private IUserRepository users;
  private IRefreshTokenRepository refreshTokens;
  private IPasswordHasher hasher;

  this(IUserRepository users, IRefreshTokenRepository refreshTokens, IPasswordHasher hasher) {
    this.users = users;
    this.refreshTokens = refreshTokens;
    this.hasher = hasher;
  }

  UserDto[] list(const Principal principal) {
    principal.require(Scope.admin);
    auto now = nowMillis();
    return users.findAll(principal.tenantId).map!(u => UserDto.from(u, now)).array;
  }

  UserDto get(const Principal principal, string id) {
    principal.require(Scope.admin);
    return UserDto.from(load(principal.tenantId, id), nowMillis());
  }

  UserDto create(const Principal principal, CreateUserRequest request) {
    principal.require(Scope.admin);
    auto now = nowMillis();

    User user;
    user.id = UserId(newId());
    user.tenantId = principal.tenantId;
    user.userName = request.userName.strip;
    user.displayName = request.displayName.strip.length > 0 ? request.displayName.strip : user.userName;
    user.email = request.email.strip;
    user.roles = parseRoles(request.roles);
    user.createdAt = now;
    user.updatedAt = now;
    user.createdBy = principal.userId;

    auto errors = validationErrors(user) ~ PasswordPolicy.problems(request.password);
    if (errors.length > 0)
      throw new ValidationException(errors);

    User existing;
    if (users.tryFindByUserName(principal.tenantId, user.userName, existing))
      throw new ConflictException("User name '" ~ user.userName ~ "' is already taken");

    user.passwordHash = hasher.hash(request.password);
    users.save(user);
    return UserDto.from(user, now);
  }

  UserDto update(const Principal principal, string id, UpdateUserRequest request) {
    principal.require(Scope.admin);
    auto now = nowMillis();
    auto user = load(principal.tenantId, id);
    bool revoke;

    if (request.displayName.strip.length > 0)
      user.displayName = request.displayName.strip;
    if (request.email.strip.length > 0)
      user.email = request.email.strip;
    if (request.roles.length > 0) {
      user.roles = parseRoles(request.roles);
      revoke = true;
    }
    if (request.isActive == "true" || request.isActive == "false") {
      user.isActive = request.isActive == "true";
      revoke = revoke || !user.isActive;
    }
    if (request.unlock) {
      user.lockedUntil = 0;
      user.failedLogins = 0;
    }
    if (request.password.length > 0) {
      auto problems = PasswordPolicy.problems(request.password);
      if (problems.length > 0)
        throw new ValidationException(problems);
      user.passwordHash = hasher.hash(request.password);
      revoke = true;
    }
    if (user.id == principal.userId && (!user.isActive || !user.hasRole(UserRole.admin)))
      throw new ConflictException("You cannot disable yourself or remove your own admin role");

    ensureValid(user);
    user.updatedAt = now;
    users.save(user);
    if (revoke)
      refreshTokens.revokeAllForUser(user.tenantId, user.id);
    return UserDto.from(user, now);
  }

  void remove(const Principal principal, string id) {
    principal.require(Scope.admin);
    if (id == principal.userId.value)
      throw new ConflictException("You cannot delete yourself");
    auto user = load(principal.tenantId, id);
    users.remove(principal.tenantId, id);
    refreshTokens.revokeAllForUser(user.tenantId, user.id);
  }

  private User load(TenantId tenant, string id) {
    User user;
    if (!users.tryFind(tenant, id, user))
      throw new NotFoundException("User", id);
    return user;
  }

  private static UserRole[] parseRoles(const string[] raw) {
    UserRole[] roles;
    string[] unknown;
    foreach (r; raw) {
      if (isMember!UserRole(r.strip))
        roles ~= parseMember!UserRole(r.strip, UserRole.viewer);
      else
        unknown ~= r;
    }
    if (unknown.length > 0) {
      import std.array : join;

      throw new ValidationException("Unknown role(s): " ~ unknown.join(", ") ~ " (allowed: "
          ~ memberValues!UserRole.join(", ") ~ ")");
    }
    return roles;
  }
}
