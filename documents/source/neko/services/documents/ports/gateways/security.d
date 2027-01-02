/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.ports.gateways.security;

import neko.services.documents.domain;

@safe:

/// Claims of an access token (JWT, RFC 7519).
struct TokenClaims {
  string issuer;
  string subject;
  string audience;
  /// tenant ("zid" claim, XSUAA compatible)
  string tenantId;
  string userName;
  string name;
  string email;
  string[] scopes;
  string tokenId;
  /// epoch seconds
  long issuedAt;
  long expiresAt;
  /// "local" or "xsuaa" — which verifier accepted the token
  string origin = "local";
}

/// Issues and verifies signed access tokens.
interface ITokenService {
  string issue(const ref TokenClaims claims);
  /// Verify signature, algorithm, expiry, issuer and audience.
  /// On failure returns false and sets `error`.
  bool verify(string token, long nowSeconds, out TokenClaims claims, out string error);
}

/// One-way password hashing.
interface IPasswordHasher {
  string hash(string password);
  bool verify(string password, string encodedHash);
  /// True if the hash was produced with outdated parameters (re-hash on login).
  bool needsRehash(string encodedHash);
}

/// Cryptographically secure random values and digests.
interface ISecretGenerator {
  /// URL-safe random string with `bytes` bytes of entropy.
  string randomToken(size_t bytes = 32);
  /// Hex encoded SHA-256 of `value`.
  string sha256Hex(string value);
}
