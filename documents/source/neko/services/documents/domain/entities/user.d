/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.domain.entities.user;

import neko.services.documents.domain.entities.base;
import neko.services.documents.domain.enumerations;
import neko.services.documents.domain.types;

@safe:

/// A user (person or technical agent) that can log in.
struct User {
  mixin TenantScoped!UserId;

  string userName;
  string displayName;
  string email;
  /// PBKDF2 hash ("pbkdf2-sha256$<iterations>$<salt>$<hash>"); never exposed.
  string passwordHash;
  UserRole[] roles;
  bool isActive = true;
  long lastLoginAt;
  int failedLogins;
  long lockedUntil;

  bool isLocked(long now) const {
    return lockedUntil > now;
  }

  bool hasRole(UserRole role) const {
    import std.algorithm : canFind;

    return roles.canFind(role);
  }
}
