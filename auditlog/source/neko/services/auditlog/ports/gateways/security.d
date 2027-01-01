/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven port: password hashing.
module neko.services.auditlog.ports.gateways.security;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

interface IPasswordHasher {
  string hash(string password);
  bool verify(string password, string hash);
}

/// Driven port: cryptographically secure random tokens, URL-safe.
interface ITokenGenerator {
  string newToken();
}

/// Claims of a token whose signature, expiry, issuer and audience were checked.
struct VerifiedIdentity {
  string tenant;
  string userId;
  string userName;
  string[] scopes;
}

/// Driven port: bearer tokens of an external identity provider (XSUAA, OIDC).
interface IBearerVerifier {
  /// Throws AuthenticationRequiredException if the token is not acceptable.
  VerifiedIdentity verify(string token);
}
