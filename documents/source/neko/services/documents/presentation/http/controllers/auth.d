/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Login and token endpoints.
///
///   POST {api}/auth/login     {"userName", "password", "tenantId"?}        → tokens
///   POST {api}/auth/token     OAuth 2.0: grant_type=password|refresh_token (form or JSON)
///   POST {api}/auth/refresh   {"refreshToken"}                              → new tokens (rotation)
///   POST {api}/auth/logout    {"refreshToken"?, "everywhere"?}              (bearer optional)
///   GET  {api}/auth/me                                                      (bearer)
///   POST {api}/auth/password  {"currentPassword", "newPassword"}            (bearer, local users)
///   GET  {api}/auth/config    public: auth mode, whether XSUAA SSO is active
module neko.services.documents.presentation.http.controllers.auth;

import vibe.data.json;
import vibe.http.router;
import vibe.http.server;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.ports.usecases;
import neko.services.documents.presentation.http.support;
import neko.services.documents.presentation.http.security;

@safe:

class AuthController {
  private IAuthenticationUseCase authentication;
  private RequestAuthenticator authenticator;
  private RateLimiter limiter;
  private string basePath;
  private bool xsuaa;

  this(IAuthenticationUseCase authentication, RequestAuthenticator authenticator, string apiPath, bool xsuaa) {
    this.authentication = authentication;
    this.authenticator = authenticator;
    this.limiter = new RateLimiter(20, 60_000);
    this.basePath = apiPath ~ "/auth";
    this.xsuaa = xsuaa;
  }

  void registerRoutes(URLRouter router) {
    router.post(basePath ~ "/login", &login);
    router.post(basePath ~ "/token", &token);
    router.post(basePath ~ "/refresh", &refresh);
    router.post(basePath ~ "/logout", &logout);
    router.get(basePath ~ "/me", &me);
    router.post(basePath ~ "/password", &changePassword);
    router.get(basePath ~ "/config", &config);
  }

  void login(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      throttle(req);
      auto body = bodyObject(req);
      LoginRequest r;
      r.tenantId = body["tenantId"].opt!string("");
      r.userName = body["userName"].opt!string(body["username"].opt!string(""));
      r.password = body["password"].opt!string("");
      r.userAgent = req.headers.get("User-Agent", "");
      r.clientAddress = clientAddressOf(req);
      writeTokens(res, authentication.login(r));
    });
  }

  /// OAuth 2.0 token endpoint (RFC 6749 §4.3 password, §6 refresh_token).
  void token(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      string param(string name) {
        auto v = req.form.get(name, "");
        if (v.length == 0 && req.json.type == Json.Type.object)
          v = req.json[name].opt!string("");
        return v;
      }

      auto grant = param("grant_type");
      if (grant == "password") {
        throttle(req);
        LoginRequest r;
        r.tenantId = param("tenant");
        r.userName = param("username");
        r.password = param("password");
        r.userAgent = req.headers.get("User-Agent", "");
        r.clientAddress = clientAddressOf(req);
        writeTokens(res, authentication.login(r));
      } else if (grant == "refresh_token") {
        writeTokens(res, authentication.refresh(RefreshRequest(param("refresh_token"),
            req.headers.get("User-Agent", ""), clientAddressOf(req))));
      } else {
        sendError(res, 400, "unsupported_grant_type", "grant_type must be 'password' or 'refresh_token'");
      }
    });
  }

  void refresh(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto body = bodyObject(req);
      writeTokens(res, authentication.refresh(RefreshRequest(body["refreshToken"].opt!string(""),
          req.headers.get("User-Agent", ""), clientAddressOf(req))));
    });
  }

  void logout(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      Principal principal;
      try
        principal = authenticator.optional(req);
      catch (AuthenticationException) {
        // an expired access token must not prevent revoking the refresh token
      }
      auto body = req.json;
      string refreshToken;
      bool everywhere;
      if (body.type == Json.Type.object) {
        refreshToken = body["refreshToken"].opt!string("");
        everywhere = body["everywhere"].opt!bool(false);
      }
      authentication.logout(principal, refreshToken, everywhere);
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void me(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = authenticator.require(req);
      auto user = serializeToJson(authentication.currentUser(principal));
      user["authMethod"] = principal.authMethod;
      user["expiresAt"] = principal.expiresAt;
      noStore(res);
      res.writeJsonBody(user, 200);
    });
  }

  void changePassword(HTTPServerRequest req, HTTPServerResponse res) {
    respond(res, () {
      auto principal = authenticator.require(req);
      auto body = bodyObject(req);
      authentication.changePassword(principal, ChangePasswordRequest(
          body["currentPassword"].opt!string(""), body["newPassword"].opt!string("")));
      res.statusCode = 204;
      res.writeVoidBody();
    });
  }

  void config(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    j["authMode"] = authenticator.authDisabled ? "none" : "jwt";
    j["xsuaa"] = xsuaa;
    j["loginEndpoint"] = basePath ~ "/login";
    res.writeJsonBody(j, 200);
  }

  private void throttle(HTTPServerRequest req) {
    if (!limiter.allow(clientAddressOf(req), nowMillis()))
      throw new HTTPStatusException(429, "Too many login attempts, try again in a minute");
  }

  private static void noStore(HTTPServerResponse res) {
    res.headers["Cache-Control"] = "no-store";
    res.headers["Pragma"] = "no-cache";
  }

  /// RFC 6749 token response (snake_case) plus the user profile.
  private static void writeTokens(HTTPServerResponse res, TokenResponse t) {
    import std.array : join;

    auto j = Json.emptyObject;
    j["access_token"] = t.accessToken;
    j["token_type"] = t.tokenType;
    j["expires_in"] = t.expiresIn;
    j["refresh_token"] = t.refreshToken;
    j["refresh_expires_in"] = t.refreshExpiresIn;
    j["scope"] = t.scopes.join(" ");
    j["user"] = serializeToJson(t.user);
    noStore(res);
    res.writeJsonBody(j, 200);
  }
}
