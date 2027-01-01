/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Authentication of the HTTP adapters (REST, OData, /auth).
///
///   xsuaa  an XSUAA binding in VCAP_SERVICES: RS256 tokens of the approuter
///          are required, scopes enforced; login happens in the approuter
///   jwt    built-in login: POST /auth/login checks user name and password
///          and issues HS256 tokens (jwtSecret); tokens are required, scopes
///          enforced (also selected by requireAuthentication = true)
///   desktop  one window for the current user of the system, with a session
///          token of its own (see security.desktop); there is no login and no API
///   open   no authentication (local development); tenant from X-Tenant-Id,
///          user from X-User-Id
module uim.platform.custom_domain.presentation.http.security.authentication;

import vibe.http.server : HTTPServerRequest;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class SecuritySetup {
  ITokenVerifier verifier;
  ITokenIssuer issuer; /// jwt mode only
  bool requireAuthentication;
  string mode = "open"; /// open | jwt | xsuaa | desktop
  DesktopSession desktop; /// desktop mode only
  string defaultTenant = "default";
  bool generatedSecret; /// jwt mode without configured jwtSecret (tokens die with the process)

  bool loginEnabled() const {
    return mode == "jwt" && issuer !is null;
  }

  /// Is the caller stored as a user account (profile, language)?
  bool hasAccounts() const {
    return loginEnabled || desktop !is null;
  }

  /// Resolve the caller of an HTTP request.
  RequestContext resolve(HTTPServerRequest req, string channel) {
    auto ctx = resolveRequestContext(req.headers.get("Authorization", ""), req.headers.get("X-Tenant-Id", ""),
      req.headers.get("X-User-Id", ""), defaultTenant, verifier);
    ctx.channel = channel;
    return ctx;
  }

  /// True if the caller may perform an operation needing the scope.
  bool permits(const RequestContext ctx, string scope_) const {
    return !requireAuthentication || ctx.hasScope(scope_);
  }

  /// The use case caller of a request: with authentication its token
  /// scopes, without (open mode) a trusted caller.
  Caller callerOf(const RequestContext ctx) const {
    return requireAuthentication ? Caller.withScopes(ctx.actor, ctx.scopes) : Caller.system(ctx.actor);
  }
}
