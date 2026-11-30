/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Login, token refresh (rotation), logout and bearer token authentication.
module neko.services.documents.application.usecases.authentication;

import std.algorithm : map;
import std.array : array;
import std.string : strip;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports;

@safe:

struct AuthSettings {
  string issuer = "neko-documents";
  string audience = "neko-documents";
  string defaultTenant = "default";
  long accessTokenTtlSeconds = 900;
  long refreshTokenTtlSeconds = 28_800;
}

class AuthenticationService : IAuthenticationUseCase {
  private IUserRepository users;
  private IRefreshTokenRepository refreshTokens;
  private ITokenService localTokens;
  /// Additional verifiers for tokens issued elsewhere (e.g. XSUAA via approuter).
  private ITokenService[] externalVerifiers;
  private IPasswordHasher hasher;
  private ISecretGenerator secrets;
  private AuthSettings settings;
  /// Pre-computed hash used to keep timing equal for unknown users.
  private string dummyHash;

  this(IUserRepository users, IRefreshTokenRepository refreshTokens, ITokenService localTokens,
      ITokenService[] externalVerifiers, IPasswordHasher hasher, ISecretGenerator secrets, AuthSettings settings) {
    this.users = users;
    this.refreshTokens = refreshTokens;
    this.localTokens = localTokens;
    this.externalVerifiers = externalVerifiers;
    this.hasher = hasher;
    this.secrets = secrets;
    this.settings = settings;
    this.dummyHash = hasher.hash(secrets.randomToken(16));
  }

  TokenResponse login(LoginRequest request) {
    auto tenant = TenantId(request.tenantId.strip.length > 0 ? request.tenantId.strip : settings.defaultTenant);
    auto now = nowMillis();
    enum invalid = "Invalid user name or password";

    if (request.userName.strip.length == 0 || request.password.length == 0)
      throw new AuthenticationException(invalid);

    User user;
    if (!users.tryFindByUserName(tenant, request.userName.strip, user)) {
      cast(void) hasher.verify(request.password, dummyHash);
      throw new AuthenticationException(invalid);
    }
    if (user.isLocked(now))
      throw new AuthenticationException("Account is temporarily locked after too many failed logins");

    if (!hasher.verify(request.password, user.passwordHash)) {
      user.failedLogins++;
      if (user.failedLogins >= PasswordPolicy.maxFailedLogins) {
        user.lockedUntil = now + PasswordPolicy.lockMillis;
        user.failedLogins = 0;
      }
      users.save(user);
      throw new AuthenticationException(invalid);
    }
    if (!user.isActive)
      throw new AuthenticationException("Account is disabled");

    user.failedLogins = 0;
    user.lockedUntil = 0;
    user.lastLoginAt = now;
    if (hasher.needsRehash(user.passwordHash))
      user.passwordHash = hasher.hash(request.password);
    users.save(user);

    return issueTokens(user, request.userAgent, request.clientAddress);
  }

  TokenResponse refresh(RefreshRequest request) {
    auto now = nowMillis();
    RefreshToken stored;
    if (request.refreshToken.length == 0 || !refreshTokens.tryFindByHash(secrets.sha256Hex(request.refreshToken), stored))
      throw new AuthenticationException("Invalid refresh token");

    if (stored.revoked) {
      // A rotated token was presented again: assume theft, end all sessions.
      if (!stored.replacedBy.isEmpty)
        refreshTokens.revokeAllForUser(stored.tenantId, stored.userId);
      throw new AuthenticationException("Refresh token has been revoked");
    }
    if (!stored.isUsable(now))
      throw new AuthenticationException("Refresh token has expired");

    User user;
    if (!users.tryFind(stored.tenantId, stored.userId.value, user) || !user.isActive || user.isLocked(now))
      throw new AuthenticationException("User is no longer allowed to log in");

    auto response = issueTokens(user, request.userAgent, request.clientAddress);
    RefreshToken successor;
    refreshTokens.tryFindByHash(secrets.sha256Hex(response.refreshToken), successor);
    stored.revoked = true;
    stored.replacedBy = successor.id;
    stored.updatedAt = now;
    refreshTokens.save(stored);
    return response;
  }

  void logout(const Principal principal, string refreshToken, bool everywhere) {
    if (refreshToken.length > 0) {
      RefreshToken stored;
      if (refreshTokens.tryFindByHash(secrets.sha256Hex(refreshToken), stored)
          && (!principal.isAuthenticated || stored.userId == principal.userId)) {
        stored.revoked = true;
        stored.updatedAt = nowMillis();
        refreshTokens.save(stored);
      }
    }
    if (everywhere && principal.isAuthenticated)
      refreshTokens.revokeAllForUser(principal.tenantId, principal.userId);
  }

  Principal authenticate(string bearerToken) {
    auto token = bearerToken.strip;
    if (token.length == 0)
      throw new AuthenticationException();

    auto nowSeconds = nowMillis() / 1000;
    TokenClaims claims;
    string error;
    bool ok = localTokens.verify(token, nowSeconds, claims, error);
    string firstError = error;
    if (!ok) {
      foreach (verifier; externalVerifiers) {
        if (verifier.verify(token, nowSeconds, claims, error)) {
          ok = true;
          break;
        }
      }
    }
    if (!ok)
      throw new AuthenticationException("Invalid access token: " ~ firstError);

    Principal p;
    p.tenantId = TenantId(claims.tenantId.length > 0 ? claims.tenantId : settings.defaultTenant);
    p.userId = UserId(claims.subject);
    p.userName = claims.userName;
    p.displayName = claims.name;
    p.email = claims.email;
    p.scopes = claims.scopes;
    p.authMethod = claims.origin;
    p.tokenId = claims.tokenId;
    p.expiresAt = claims.expiresAt;

    if (claims.origin == "local") {
      // tokens of disabled / deleted users stop working immediately
      User user;
      if (!users.tryFind(p.tenantId, p.userId.value, user) || !user.isActive)
        throw new AuthenticationException("User is no longer active");
    }
    return p;
  }

  void changePassword(const Principal principal, ChangePasswordRequest request) {
    if (principal.authMethod != "local")
      throw new ValidationException("Password of externally authenticated users is managed by the identity provider");
    User user;
    if (!users.tryFind(principal.tenantId, principal.userId.value, user))
      throw new NotFoundException("User", principal.userId.value);
    if (!hasher.verify(request.currentPassword, user.passwordHash))
      throw new AuthenticationException("Current password is wrong");
    auto problems = PasswordPolicy.problems(request.newPassword);
    if (problems.length > 0)
      throw new ValidationException(problems);
    user.passwordHash = hasher.hash(request.newPassword);
    user.updatedAt = nowMillis();
    users.save(user);
    refreshTokens.revokeAllForUser(user.tenantId, user.id);
  }

  UserDto currentUser(const Principal principal) {
    if (principal.authMethod == "local") {
      User user;
      if (users.tryFind(principal.tenantId, principal.userId.value, user))
        return UserDto.from(user, nowMillis());
    }
    UserDto dto;
    dto.id = principal.userId.value;
    dto.tenantId = principal.tenantId.value;
    dto.userName = principal.userName;
    dto.displayName = principal.displayName.length > 0 ? principal.displayName : principal.userName;
    dto.email = principal.email;
    dto.scopes = principal.scopes.dup;
    dto.isActive = true;
    return dto;
  }

  private TokenResponse issueTokens(const ref User user, string userAgent, string clientAddress) {
    auto now = nowMillis();
    TokenClaims claims;
    claims.issuer = settings.issuer;
    claims.audience = settings.audience;
    claims.subject = user.id.value;
    claims.tenantId = user.tenantId.value;
    claims.userName = user.userName;
    claims.name = user.displayName;
    claims.email = user.email;
    claims.scopes = AccessPolicy.scopeClaims(user.roles);
    claims.tokenId = newId();
    claims.issuedAt = now / 1000;
    claims.expiresAt = claims.issuedAt + settings.accessTokenTtlSeconds;

    auto refreshValue = secrets.randomToken(32);
    RefreshToken record;
    record.id = RefreshTokenId(newId());
    record.tenantId = user.tenantId;
    record.userId = user.id;
    record.createdBy = user.id;
    record.tokenHash = secrets.sha256Hex(refreshValue);
    record.createdAt = now;
    record.updatedAt = now;
    record.expiresAt = now + settings.refreshTokenTtlSeconds * 1000;
    record.userAgent = userAgent;
    record.clientAddress = clientAddress;
    refreshTokens.save(record);

    TokenResponse response;
    response.accessToken = localTokens.issue(claims);
    response.expiresIn = settings.accessTokenTtlSeconds;
    response.refreshToken = refreshValue;
    response.refreshExpiresIn = settings.refreshTokenTtlSeconds;
    response.scopes = claims.scopes;
    response.user = UserDto.from(user, now);
    return response;
  }
}
