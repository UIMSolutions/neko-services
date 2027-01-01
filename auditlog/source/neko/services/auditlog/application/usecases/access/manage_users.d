/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.access.manage_users;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

class ManageUsersUseCase : IManageUsersUseCase {
  protected IAuditUserRepository users;
  protected IAuditRoleRepository roles;
  protected IAuditSessionRepository sessions;
  protected IPasswordHasher hasher;

  this(IAuditUserRepository users, IAuditRoleRepository roles, IAuditSessionRepository sessions, IPasswordHasher hasher) {
    this.users = users;
    this.roles = roles;
    this.sessions = sessions;
    this.hasher = hasher;
  }

  UserInfo[] listUsers(const Caller caller) {
    caller.require(Permission.usersManage);
    auto list = users.findByTenant(caller.tenantId);
    list.sort!((a, b) => a.userName < b.userName);
    return list.map!(u => infoOf(u)).array;
  }

  UserInfo createUser(const Caller caller, SaveUserRequest request) {
    caller.require(Permission.usersManage);
    auto name = request.userName.strip;
    if (name.length == 0 || name.length > 100)
      throw new AuditValidationException("The user name needs 1 to 100 characters");
    if (!users.findByUserName(caller.tenantId, name).isNull)
      throw new RecordConflictException("This user name exists already");
    AccessPolicy.ensurePasswordStrength(request.password);
    ensureGrantable(caller, request.roles);

    auto user = AuditUser(caller.tenantId);
    user.createdBy = caller.userId;
    user.userName = name;
    apply(user, request);
    users.save(user);
    return infoOf(user);
  }

  UserInfo updateUser(const Caller caller, string id, SaveUserRequest request) {
    auto user = requireUser(caller, id);
    // Both directions: not raising others above oneself, and not stripping someone stronger
    ensureGrantable(caller, user.roles);
    ensureGrantable(caller, request.roles);
    if (user.id.idText == caller.userId.idText && !request.active)
      throw new AuditValidationException("You cannot deactivate yourself");
    if (request.password.length)
      AccessPolicy.ensurePasswordStrength(request.password);
    apply(user, request);
    user.updatedBy = caller.userId;
    user.updatedAt = currentTime();
    users.update(user);
    if (!user.active || request.password.length)
      endSessions(user);
    return infoOf(user);
  }

  void deleteUser(const Caller caller, string id) {
    auto user = requireUser(caller, id);
    ensureGrantable(caller, user.roles);
    if (user.id.idText == caller.userId.idText)
      throw new AuditValidationException("You cannot delete yourself");
    endSessions(user);
    users.remove(user);
  }

  RoleInfo[] listRoles(const Caller caller) {
    caller.require(Permission.usersManage);
    RoleInfo[] result;
    foreach (r; AccessPolicy.builtinRoles)
      if (r.permissions.all!(p => caller.may(p)))
        result ~= RoleInfo(r.name, r.description, r.permissions.map!(p => cast(string) p).array, true);
    foreach (r; roles.findByTenant(caller.tenantId))
      result ~= RoleInfo(r.name, r.description, r.permissions, false);
    return result;
  }

  RoleInfo createRole(const Caller caller, RoleInfo info) {
    caller.require(Permission.usersManage);
    auto name = info.name.strip;
    if (!isValidTenantKey(name))
      throw new AuditValidationException("Role names use letters, digits, - and _");
    if (AccessPolicy.isBuiltin(name) || findRole(caller.tenantId, name) != AuditRole.init)
      throw new RecordConflictException("This role exists already");
    AccessPolicy.ensureMayGrant(caller, info.permissions.map!(p => toPermission(p)).array);
    auto role = AuditRole(caller.tenantId);
    role.createdBy = caller.userId;
    role.name = name;
    role.description = info.description;
    role.permissions = info.permissions;
    roles.save(role);
    return RoleInfo(role.name, role.description, role.permissions, false);
  }

  void deleteRole(const Caller caller, string name) {
    caller.require(Permission.usersManage);
    if (AccessPolicy.isBuiltin(name))
      throw new AuditValidationException("Built-in roles cannot be deleted");
    auto role = findRole(caller.tenantId, name);
    if (role.isNull)
      throw new RecordNotFoundException("Role not found");
    if (users.findByTenant(caller.tenantId).any!(u => u.roles.canFind(name)))
      throw new RecordConflictException("The role is still assigned to users");
    roles.remove(role);
  }

  private AuditUser requireUser(const Caller caller, string id) {
    caller.require(Permission.usersManage);
    auto user = users.findById(caller.tenantId, toId!AuditUserId(id));
    if (user.isNull)
      throw new RecordNotFoundException("User not found");
    return user;
  }

  private AuditRole findRole(TenantId tenant, string name) {
    foreach (r; roles.findByTenant(tenant))
      if (r.name == name)
        return r;
    return AuditRole.init;
  }

  private void ensureGrantable(const Caller caller, string[] roleNames) {
    auto custom = roles.findByTenant(caller.tenantId);
    foreach (name; roleNames)
      if (!AccessPolicy.isBuiltin(name) && !custom.any!(r => r.name == name))
        throw new AuditValidationException("Unknown role: " ~ name);
    AccessPolicy.ensureMayGrant(caller, AccessPolicy.permissionsOf(roleNames, custom));
  }

  private void apply(ref AuditUser user, SaveUserRequest request) {
    user.displayName = request.displayName.strip;
    user.email = request.email.strip;
    user.roles = request.roles;
    user.language = request.language;
    user.active = request.active;
    if (request.password.length)
      user.passwordHash = hasher.hash(request.password);
  }

  private void endSessions(AuditUser user) {
    foreach (s; sessions.findByTenant(user.tenantId))
      if (s.userRef == user.id.idText)
        sessions.remove(s);
  }

  private static UserInfo infoOf(AuditUser u) {
    return UserInfo(u.id.idText, u.userName, u.displayName, u.email, u.roles, u.language, u.active);
  }
}
