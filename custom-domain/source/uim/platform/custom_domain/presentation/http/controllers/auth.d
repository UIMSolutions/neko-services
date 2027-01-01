/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Login and session endpoints of the built-in JWT authentication:
///
///   GET    /auth/config      {mode, loginRequired, languages, defaultLanguage}   public
///   POST   /auth/login       {username, password, tenant?}  → {access_token, token_type, expires_in, scope, user}
///   GET    /auth/me          the caller (user, tenant, scopes, roles, language)
///   PATCH  /auth/me          {displayName?, email?, language?}  change the own profile
///   POST   /auth/password    {currentPassword, newPassword}     change the own password
///   POST   /auth/logout      stateless: the client discards its token (204)
///
/// In xsuaa mode the approuter logs users in; /auth/login answers 404.
/// Messages follow Accept-Language (supportedLanguages).
module uim.platform.custom_domain.presentation.http.controllers.auth;

import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// Largest body of a login or profile request.
private enum size_t maxAuthBody = 64 * 1024;

class AuthController {
  protected CustomDomainPorts ports;
  protected SecuritySetup security;
  protected string root;
  protected string defaultLanguage;

  this(CustomDomainPorts ports, SecuritySetup security, string defaultLanguage = "en", string root = "/auth") {
    this.ports = ports;
    this.security = security;
    this.defaultLanguage = defaultLanguage;
    this.root = "/" ~ root.strip("/");
  }

  void registerRoutes(URLRouter router) {
    router.get(root ~ "/config", &config);
    router.post(root ~ "/login", &login);
    router.get(root ~ "/me", &me);
    router.patch(root ~ "/me", &profile);
    router.post(root ~ "/password", &password);
    router.post(root ~ "/logout", &logout);
  }

  void config(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto j = Json.emptyObject;
    j["mode"] = security.mode;
    j["loginRequired"] = security.loginEnabled;
    j["loginUrl"] = security.loginEnabled ? root ~ "/login" : "";
    j["defaultTenant"] = security.defaultTenant;
    j["languages"] = texts(supportedLanguages);
    j["defaultLanguage"] = defaultLanguage;
    send(res, 200, j);
  }

  void login(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    if (!security.loginEnabled) {
      send(res, 404, error("404", localizedMessage(CustomDomainException.ruleViolation(security.mode == "xsuaa"
          ? "auth.approuter" : "auth.loginDisabled"))));
      return;
    }
    try {
      auto body = CustomDomainRestController.readJsonBody(req, maxAuthBody);

      LoginRequest r;
      auto tenant = textOf(body, "tenant").strip;
      r.tenantId = TenantId(tenant.length ? tenant : req.headers.get("X-Tenant-Id", security.defaultTenant));
      r.username = textOf(body, "username");
      r.password = textOf(body, "password");
      if (r.username.strip.length == 0 || r.password.length == 0)
        throw CustomDomainException.invalid("auth.missingCredentials");
      auto result = ports.authentication.login(r);
      auto j = Json.emptyObject;
      j["access_token"] = result.token.accessToken;
      j["token_type"] = result.token.tokenType;
      j["expires_in"] = result.token.expiresIn;
      j["scope"] = result.scopes.join(" ");
      j["user"] = userJson(result.user, r.tenantId.value, result.scopes);
      send(res, 200, j);
    } catch (CustomDomainException e) {
      auto status = e.kind == CustomDomainErrorKind.invalid ? 400 : 401;
      send(res, status, error(status.to!string, localizedMessage(e)));
    } catch (Exception e) {
      logServiceEvent("error", "login failed", Json(["error": Json(e.msg)]));
      send(res, 500, error("500", localizedMessage(new Exception("Internal error"))));
    }
  }

  void me(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto ctx = security.resolve(req, "auth");
    if (security.requireAuthentication && !ctx.authenticated) {
      send(res, 401, error("401", localizedMessage(new Exception("A valid bearer token is required"))));
      return;
    }
    auto j = Json.emptyObject;
    j["authenticated"] = ctx.authenticated;
    j["mode"] = security.mode;
    j["user"] = ctx.actor;
    j["displayName"] = ctx.userName.length ? ctx.userName : ctx.actor;
    j["tenant"] = ctx.tenantId;
    j["language"] = currentLanguage;
    j["scopes"] = texts(security.requireAuthentication ? ctx.scopes : knownScopes);
    if (security.loginEnabled && ctx.authenticated) {
      try {
        auto u = ports.users.getUser(TenantId(ctx.tenantId), UserAccountId(ctx.actor));
        j["displayName"] = u.displayName;
        j["email"] = u.email;
        j["language"] = u.language;
        j["roles"] = texts(u.roles);
      } catch (Exception) {
      }
    }
    send(res, 200, j);
  }

  void profile(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto ctx = security.resolve(req, "auth");
    if (!security.loginEnabled || !ctx.authenticated) {
      send(res, 401, error("401", localizedMessage(CustomDomainException.unauthorized("auth.tokenRequired"))));
      return;
    }
    try {
      auto body = CustomDomainRestController.readJsonBody(req, maxAuthBody);
      UpdateProfileRequest r;
      r.tenantId = TenantId(ctx.tenantId);
      r.actor = UserId(ctx.actor);
      if ("displayName" in body)
        r.displayName = textOf(body, "displayName");
      if ("email" in body)
        r.email = textOf(body, "email");
      if ("language" in body)
        r.language = textOf(body, "language");
      auto u = ports.authentication.updateProfile(r);
      send(res, 200, userJson(u, ctx.tenantId, ctx.scopes));
    } catch (CustomDomainException e) {
      send(res, statusOf(e.kind), error(statusOf(e.kind).to!string, localizedMessage(e)));
    }
  }

  void password(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto ctx = security.resolve(req, "auth");
    if (!security.loginEnabled || !ctx.authenticated) {
      send(res, 401, error("401", localizedMessage(CustomDomainException.unauthorized("auth.tokenRequired"))));
      return;
    }
    try {
      auto body = CustomDomainRestController.readJsonBody(req, maxAuthBody);
      ChangePasswordRequest r;
      r.tenantId = TenantId(ctx.tenantId);
      r.actor = UserId(ctx.actor);
      r.currentPassword = textOf(body, "currentPassword");
      r.newPassword = textOf(body, "newPassword");
      ports.authentication.changePassword(r);
      res.statusCode = 204;
      res.writeVoidBody();
    } catch (CustomDomainException e) {
      send(res, statusOf(e.kind), error(statusOf(e.kind).to!string, localizedMessage(e)));
    }
  }

  void logout(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    res.statusCode = 204;
    res.writeVoidBody();
  }

  static Json userJson(const UserAccount u, string tenant, const string[] scopes) {
    auto j = Json.emptyObject;
    j["id"] = u.id.value;
    j["displayName"] = u.displayName;
    j["email"] = u.email;
    j["language"] = u.language;
    j["tenant"] = tenant;
    j["roles"] = texts(u.roles);
    j["scopes"] = texts(scopes);
    return j;
  }

  protected static Json error(string code, string message) {
    return Json(["error": Json(["code": Json(code), "message": Json(message)])]);
  }

  protected static void send(HTTPServerResponse res, int status, Json body) @trusted {
    res.headers["Cache-Control"] = "no-store";
    res.writeJsonBody(body, status);
  }
}
