/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.ports.repositories.users;

import neko.services.documents.domain;
import neko.services.documents.ports.repositories.repository;

@safe:

interface IUserRepository : ITenantRepository!User {
  /// Case-insensitive lookup by user name within a tenant.
  bool tryFindByUserName(TenantId tenant, string userName, out User user);
}

interface IRefreshTokenRepository : ITenantRepository!RefreshToken {
  /// Lookup by SHA-256 hash of the token value (across tenants).
  bool tryFindByHash(string tokenHash, out RefreshToken token);
  /// Revoke all refresh tokens of a user (logout everywhere, password change, reuse detection).
  size_t revokeAllForUser(TenantId tenant, UserId user);
}
