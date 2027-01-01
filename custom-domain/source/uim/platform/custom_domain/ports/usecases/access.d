/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports of the built-in login and of the identity and access
/// management (users and roles).
module uim.platform.custom_domain.ports.usecases.access;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IAuthenticate {
  /// Check the credentials and issue an access token (throws unauthorized).
  LoginResult login(LoginRequest r);
  /// Change the own password (the current one must be given).
  void changePassword(ChangePasswordRequest r);
  /// Change the own profile (display name, e-mail, language).
  UserAccount updateProfile(UpdateProfileRequest r);
}

interface IManageUsers {
  UserAccount createUser(CreateUserRequest r);
  UserAccount updateUser(UpdateUserRequest r);
  UserAccount getUser(TenantId t, UserAccountId id);
  UserAccount[] listUsers(TenantId t);
  /// The scopes granted by the roles of the user.
  string[] scopesOf(TenantId t, const UserAccount u);
  /// May tokens issued to the user still be used (the account exists and no
  /// administrator locked it)?
  bool hasAccess(TenantId t, UserAccountId id);

  /// Refused for the own account and for the last administrator.
  void deleteUser(TenantId t, UserAccountId id, UserId actor);
  /// Unlock a temporarily or administratively locked account.
  UserAccount unlockUser(TenantId t, UserAccountId id, UserId actor);
  /// Create the administrator if the tenant has no users; returns true if created.
  bool ensureAdministrator(TenantId t, string name, string password);
}

interface IManageRoles : IManageResource!(Role, RoleId, RoleInput) {
  /// Create the missing built-in roles; returns the number created.
  size_t ensureBuiltInRoles(TenantId t);
}
