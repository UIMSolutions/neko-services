/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Requests and results of the built-in login, the own profile, the user
/// administration.
module uim.platform.custom_domain.application.dtos.access;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

struct IssuedToken {
  string accessToken;
  string tokenType = "Bearer";
  long expiresIn; /// seconds
  long expiresAt; /// unix time
}

struct LoginRequest {
  TenantId tenantId;
  string username;
  string password;
}

struct LoginResult {
  IssuedToken token;
  UserAccount user;
  string[] scopes;
}

struct ChangePasswordRequest {
  TenantId tenantId;
  UserId actor; /// the user changing the own password
  string currentPassword;
  string newPassword;
}

struct UpdateProfileRequest {
  TenantId tenantId;
  UserId actor; /// the user changing the own profile
  Patch!string displayName;
  Patch!string email;
  Patch!string language;
}

struct CreateUserRequest {
  TenantId tenantId;
  UserId actor;
  string id;
  string displayName;
  string email;
  string language; /// "" = default of the tenant, else of the service
  string password;
  string[] roles;
  bool locked;
}

struct UpdateUserRequest {
  TenantId tenantId;
  UserId actor;
  string id;
  Patch!string displayName;
  Patch!string email;
  Patch!string language;
  Patch!string password;
  Patch!(string[]) roles;
  Patch!bool locked;
}

/// Result of purging the audit log.
struct PurgeResult {
  long entries;
}
