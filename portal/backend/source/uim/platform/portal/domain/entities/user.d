/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A user account of the portal.
module uim.platform.portal.domain.entities.user;

import uim.platform.portal.domain.types;

@safe:

struct User {
  UserId id;
  /// Unique login name (lower case).
  string username;
  string displayName;
  string email;
  /// Encoded by the password hasher port; never leaves the backend.
  string passwordHash;
  RoleId[] roleIds;
  /// Preferred language of the web interface ("en", "de").
  string locale = "en";
  bool active = true;
  long createdAt;
  long updatedAt;
  long lastLoginAt;
}
