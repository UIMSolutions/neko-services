/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: logins and sessions.
module neko.services.auditlog.ports.usecases.access;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IAuthenticateUseCase {
  LoginResult login(LoginRequest request);
  /// Caller of a session token. Throws AuthenticationRequiredException if it is not valid.
  Caller resolve(string token);
  /// Caller of an identity that an external provider vouches for.
  Caller resolve(VerifiedIdentity identity);
  void logout(string token);
  void changePassword(const Caller caller, string oldPassword, string newPassword);
  void changeLanguage(const Caller caller, string language);
  /// Creates the first administrator of a tenant. Does nothing if the tenant has users.
  void ensureInitialAdmin(TenantId tenantId, string userName, string password);
  bool hasUsers(TenantId tenantId);
}

/// Driving port: users and roles of the caller's tenant.
interface IManageUsersUseCase {
  UserInfo[] listUsers(const Caller caller);
  UserInfo createUser(const Caller caller, SaveUserRequest request);
  UserInfo updateUser(const Caller caller, string id, SaveUserRequest request);
  void deleteUser(const Caller caller, string id);
  RoleInfo[] listRoles(const Caller caller);
  RoleInfo createRole(const Caller caller, RoleInfo role);
  void deleteRole(const Caller caller, string name);
}

/// Driving port: the tenant registry.
interface IManageTenantsUseCase {
  TenantInfo[] listTenants(const Caller caller);
  TenantInfo createTenant(const Caller caller, CreateTenantRequest request);
  void setTenantActive(const Caller caller, string key, bool active);
  /// Keys of all active tenants, for background work.
  TenantId[] activeTenants();
}
