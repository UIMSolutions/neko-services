/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.application.dtos.users;

import std.algorithm : map;
import std.array : array;
import neko.services.documents.domain;

@safe:

/// Public view of a user (never contains the password hash).
struct UserDto {
  string id;
  string tenantId;
  string userName;
  string displayName;
  string email;
  string[] roles;
  string[] scopes;
  bool isActive;
  bool isLocked;
  long lastLoginAt;
  long createdAt;
  long updatedAt;

  static UserDto from(const User u, long now) {
    UserDto d;
    d.id = u.id.value;
    d.tenantId = u.tenantId.value;
    d.userName = u.userName;
    d.displayName = u.displayName;
    d.email = u.email;
    d.roles = u.roles.map!(r => cast(string) r).array;
    d.scopes = AccessPolicy.scopeClaims(u.roles);
    d.isActive = u.isActive;
    d.isLocked = u.isLocked(now);
    d.lastLoginAt = u.lastLoginAt;
    d.createdAt = u.createdAt;
    d.updatedAt = u.updatedAt;
    return d;
  }
}

struct CreateUserRequest {
  string userName;
  string displayName;
  string email;
  string password;
  string[] roles;
}

/// Fields left empty/null are not changed.
struct UpdateUserRequest {
  string displayName;
  string email;
  string[] roles;
  /// "true" / "false" / "" (unchanged)
  string isActive;
  /// new password (admin reset), empty = unchanged
  string password;
  /// unlock a locked account
  bool unlock;
}
