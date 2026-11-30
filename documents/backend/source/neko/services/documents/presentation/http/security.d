/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Request authentication (bearer token → Principal), CORS / security headers
/// and a login rate limiter.
module neko.services.documents.presentation.http.security;

import std.algorithm : canFind, startsWith;
import std.string : strip;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;

@safe:

class RequestAuthenticator {
  private IAuthenticationUseCase authentication;
  private bool disabled;
  private string defaultTenant;

  this(IAuthenticationUseCase authentication, bool disabled, string defaultTenant) {
    this.authentication = authentication;
    this.disabled = disabled;
    this.defaultTenant = defaultTenant;
  }

  /// The authenticated caller; throws AuthenticationException (→ 401).
  Principal require(HTTPServerRequest req) {
    if (disabled)
      return developmentPrincipal(req);
    return authentication.authenticate(bearerToken(req));
  }

  /// The caller if a token is present, otherwise an anonymous principal.
  Principal optional(HTTPServerRequest req) {
    if (disabled)
      return developmentPrincipal(req);
    auto token = bearerToken(req);
    if (token.length == 0)
      return Principal.init;
    return authentication.authenticate(token);
  }

  bool authDisabled() const {
    return disabled;
  }

  /// authMode "none": every request is an admin of X-Tenant-Id (development only).
  private Principal developmentPrincipal(HTTPServerRequest req) {
    Principal p;
    p.tenantId = TenantId(req.headers.get("X-Tenant-Id", defaultTenant));
    p.userId = UserId(req.headers.get("X-User-Id", "developer"));
    p.userName = p.userId.value;
    p.displayName = "Developer (auth disabled)";
    p.scopes = AccessPolicy.scopeClaims([UserRole.admin]);
    p.authMethod = "development";
    return p;
  }

  static string bearerToken(HTTPServerRequest req) {
    auto header = req.headers.get("Authorization", "").strip;
    if (header.length > 7 && (header.startsWith("Bearer ") || header.startsWith("bearer ")))
      return header[7 .. $].strip;
    return "";
  }
}

/// Adds security headers to every response and answers CORS pre-flights for
/// the configured origins.
class SecurityHeaders {
  private string[] corsOrigins;

  this(string[] corsOrigins) {
    this.corsOrigins = corsOrigins;
  }

  void handle(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Referrer-Policy"] = "no-referrer";
    res.headers["X-Frame-Options"] = "SAMEORIGIN";

    auto origin = req.headers.get("Origin", "");
    if (origin.length > 0 && corsOrigins.canFind(origin)) {
      res.headers["Access-Control-Allow-Origin"] = origin;
      res.headers["Vary"] = "Origin";
      res.headers["Access-Control-Allow-Headers"] = "Authorization, Content-Type, X-Tenant-Id, X-CSRF-Token, OData-Version, OData-MaxVersion";
      res.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS";
      res.headers["Access-Control-Expose-Headers"] = "Content-Disposition, ETag, X-Version-Label";
      res.headers["Access-Control-Max-Age"] = "600";
      if (req.method == HTTPMethod.OPTIONS) {
        res.statusCode = 204;
        res.writeVoidBody();
      }
    }
  }
}

/// Fixed-window limiter (per key, e.g. client address) for the login endpoint.
class RateLimiter {
  private struct Window {
    long start;
    int count;
  }

  private Window[string] windows;
  private int limit;
  private long windowMillis;

  this(int limit = 20, long windowMillis = 60_000) {
    this.limit = limit;
    this.windowMillis = windowMillis;
  }

  /// False if `key` exceeded the limit in the current window.
  bool allow(string key, long now) {
    if (windows.length > 10_000)
      windows = null; // bounded memory
    auto w = &windows.require(key, Window(now, 0));
    if (now - w.start >= windowMillis) {
      w.start = now;
      w.count = 0;
    }
    return ++w.count <= limit;
  }
}

///
unittest {
  auto limiter = new RateLimiter(2, 1000);
  assert(limiter.allow("a", 0) && limiter.allow("a", 10) && !limiter.allow("a", 20));
  assert(limiter.allow("b", 20));
  assert(limiter.allow("a", 1000));
}
