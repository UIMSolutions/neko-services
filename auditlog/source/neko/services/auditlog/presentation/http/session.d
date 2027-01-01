/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.http.session;

import vibe.core.task : TaskLocal;
import vibe.http.common : Cookie, HTTPMethod;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.odata;
import neko.services.auditlog.presentation.rest;

@safe:

/// What the HTTP layer knows about the running request.
final class RequestScope {
  Caller caller;
  string token; /// session token, if that was the credential
  Translator translator;
  string clientAddress; /// without the port
  string userAgent;
}

/// TaskLocal cannot hold class references directly.
private struct CurrentRequest {
  RequestScope state;
}

private TaskLocal!CurrentRequest current;

/// Scope of the running request. RequestGate creates a new one for each request,
/// because a connection's task serves many.
RequestScope requestScope() {
  if (current.storage.state is null)
    current.storage.state = new RequestScope();
  return current.storage.state;
}

Caller currentCaller() {
  return requestScope.caller;
}

enum string sessionCookie = "al_session";
enum string languageCookie = "al_language";

/// Finds out who sends a request and rejects cross-site changes.
final class RequestGate {
  private IAuthenticateUseCase authenticate;
  private IBearerVerifier verifier;
  private const AuditLogConfig config;
  private string localToken;

  /// `localToken` guards the desktop mode: the port is open to every program on the
  /// machine, but only our window knows the token.
  this(IAuthenticateUseCase authenticate, IBearerVerifier verifier, const AuditLogConfig config, string localToken) {
    this.authenticate = authenticate;
    this.verifier = verifier;
    this.config = config;
    this.localToken = localToken;
  }

  /// First handler of every request.
  void enter(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data:; object-src 'none'; "
      ~ "base-uri 'none'; form-action 'self'; frame-ancestors 'none'";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Referrer-Policy"] = "same-origin";

    auto state = new RequestScope();
    current.storage.state = state;
    state.clientAddress = req.clientAddress.toAddressString();
    state.userAgent = req.headers.get("User-Agent", "");
    auto language = req.cookies.get(languageCookie, "");
    state.translator = Translator.choose(language, req.headers.get("Accept-Language", ""), config.defaultLanguage);
    try {
      identify(req, state);
      // Without a choice in this browser, the one in the user's profile counts
      if (language.length == 0 && state.caller.language.length)
        state.translator = Translator.choose(state.caller.language, "", config.defaultLanguage);
    } catch (AuthenticationRequiredException) {
      // Stays anonymous: pages lead to the login, the API answers 401
    }

    if (req.method != HTTPMethod.GET && req.method != HTTPMethod.HEAD && req.method != HTTPMethod.OPTIONS
        && !isSameSite(req)) {
      res.statusCode = 403;
      res.writeBody(`{"statusMessage":"Cross-site request refused"}`, "application/json");
    }
  }

  /// Browsers add cookies to requests from other sites, but those cannot set these headers.
  private static bool isSameSite(HTTPServerRequest req) {
    return req.headers.get("Authorization", "").startsWith("Bearer ")
      || req.headers.get("HX-Request", "") == "true"
      || req.contentType.startsWith("application/json");
  }

  private void identify(HTTPServerRequest req, RequestScope state) {
    auto authorization = req.headers.get("Authorization", "");
    auto bearer = authorization.startsWith("Bearer ") ? authorization["Bearer ".length .. $].strip : "";
    auto token = bearer.length ? bearer : req.cookies.get(sessionCookie, "");

    final switch (cast(AuthMode) config.authMode) {
    case AuthMode.local:
      if (localToken.length && token == localToken)
        state.caller = localCaller();
      break;
    case AuthMode.headers:
      auto user = req.headers.get("X-User-Id", "");
      auto tenant = req.headers.get("X-Tenant-Id", config.defaultTenant);
      if (user.length == 0 || !isValidTenantKey(tenant))
        break;
      state.caller.tenantId = toId!TenantId(tenant);
      state.caller.userId = toId!UserId(user);
      state.caller.userName = state.caller.displayName = user;
      state.caller.authMethod = "headers";
      state.caller.permissions = AccessPolicy.permissionsOf([AccessPolicy.administrator], null);
      break;
    case AuthMode.session:
      if (token.length == 0)
        break;
      if (token.count('.') == 2 && verifier !is null)
        state.caller = authenticate.resolve(verifier.verify(token));
      else {
        state.caller = authenticate.resolve(token);
        state.token = token;
      }
      break;
    }
  }

  private Caller localCaller() {
    import std.process : environment;

    auto name = environment.get("USER", "local");
    Caller c;
    c.tenantId = toId!TenantId(config.defaultTenant);
    c.userId = toId!UserId(name);
    c.userName = c.displayName = name;
    c.authMethod = "local";
    // One user, one tenant: nothing to manage there
    c.permissions = allPermissions.filter!(p => p != Permission.usersManage && p != Permission.tenantsManage).array;
    return c;
  }
}

void setSessionCookie(HTTPServerResponse res, string token, const AuditLogConfig config) {
  auto cookie = new Cookie();
  cookie.value = token;
  cookie.path = "/";
  cookie.httpOnly = true;
  cookie.secure = config.secureCookies || config.tlsCert.length > 0;
  cookie.sameSite = Cookie.SameSite.lax;
  cookie.maxAge = config.sessionHours.hours;
  res.cookies[sessionCookie] = cookie;
}
