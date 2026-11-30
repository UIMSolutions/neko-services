/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.application.dtos.auth;

import std.algorithm : canFind;
import neko.services.documents.domain;
import neko.services.documents.application.dtos.users;

@safe:

/// The authenticated caller of a use case.
struct Principal {
  TenantId tenantId;
  UserId userId;
  string userName;
  string displayName;
  string email;
  /// raw scope claims of the token
  string[] scopes;
  /// "local" (token issued by this service), "xsuaa" (forwarded by approuter) or "anonymous"
  string authMethod = "anonymous";
  string tokenId;
  long expiresAt;

  bool isAuthenticated() const {
    return authMethod != "anonymous";
  }

  bool can(Scope required) const {
    return AccessPolicy.grants(scopes, required);
  }

  /// Throw AccessDeniedException if `required` is not granted.
  void require(Scope required) const {
    if (!isAuthenticated)
      throw new AuthenticationException();
    if (!can(required))
      throw new AccessDeniedException("Scope '" ~ cast(string) required ~ "' is required");
  }
}

struct LoginRequest {
  string tenantId;
  string userName;
  string password;
  string userAgent;
  string clientAddress;
}

struct RefreshRequest {
  string refreshToken;
  string userAgent;
  string clientAddress;
}

struct ChangePasswordRequest {
  string currentPassword;
  string newPassword;
}

/// OAuth 2.0 style token response (RFC 6749 §5.1).
struct TokenResponse {
  string accessToken;
  string tokenType = "Bearer";
  /// seconds
  long expiresIn;
  string refreshToken;
  long refreshExpiresIn;
  string[] scopes;
  UserDto user;
}
