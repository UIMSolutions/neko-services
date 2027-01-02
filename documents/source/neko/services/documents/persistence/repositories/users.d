/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.persistence.repositories.users;

import std.uni : sicmp;
import neko.services.documents.domain;
import neko.services.documents.ports;
import neko.services.documents.persistence.records;
import neko.services.documents.persistence.repositories.tenant;

@safe:

class MemoryUserRepository : MemoryTenantRepository!User, IUserRepository {
  this() {
    super(Collections.users);
  }

  bool tryFindByUserName(TenantId tenant, string userName, out User user) {
    if (auto bucket = tenant.value in data)
      foreach (ref u; *bucket)
        if (sicmp(u.userName, userName) == 0) {
          user = u;
          return true;
        }
    return false;
  }
}

class MemoryRefreshTokenRepository : MemoryTenantRepository!RefreshToken, IRefreshTokenRepository {
  this() {
    super(Collections.refreshTokens);
  }

  bool tryFindByHash(string tokenHash, out RefreshToken token) {
    foreach (ref bucket; data)
      foreach (ref t; bucket)
        if (t.tokenHash == tokenHash) {
          token = t;
          return true;
        }
    return false;
  }

  size_t revokeAllForUser(TenantId tenant, UserId user) {
    size_t n;
    if (auto bucket = tenant.value in data)
      foreach (ref t; *bucket)
        if (t.userId == user && !t.revoked) {
          t.revoked = true;
          n++;
        }
    if (n > 0)
      dirty = true;
    return n;
  }
}
