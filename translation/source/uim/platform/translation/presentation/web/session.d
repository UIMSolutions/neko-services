/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Session handling of the web console: caller, language, CSRF protection,
/// flash messages, login, logout, password change and profile.
///
/// The console keeps the token of the built-in login in an HttpOnly,
/// SameSite=Strict cookie and has it verified with every request, so changed
/// roles and locks apply at once. Every change needs the CSRF token (form
/// field _csrf or header X-CSRF-Token, compared with a second cookie).
module uim.platform.translation.presentation.web.session;

import std.base64 : Base64URLNoPadding;
import std.string : representation;
import vibe.http.common : Cookie;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Text for a cookie. Not percent-encoded: vibe.d writes the decoded value, so
/// a quote would break off the answer and a line break could add headers.
string cookieText(string text) @trusted {
  return Base64URLNoPadding.encode(text.representation).idup;
}

/// "" if it is not such a text.
string textOfCookie(string value) @trusted {
  import std.utf : validate;

  try {
    auto text = cast(string) Base64URLNoPadding.decode(value).idup;
    validate(text);
    return text;
  } catch (Exception)
    return "";
}

///
unittest {
  assert(cookieText("a \"b\"; ü\r\n").all!(c => c != '"' && c != ';' && c > 0x20));
  assert(textOfCookie(cookieText("a \"b\"; ü\r\n")) == "a \"b\"; ü\r\n" && textOfCookie("%%%") == "");
}

/// Path of the web console.
enum string consolePath = "/ui";

abstract class WebSessionController {
  protected enum tokenCookie = "th_token";
  protected enum csrfCookie = "th_csrf";
  protected enum languageCookie = "th_language";
  protected enum flashCookie = "th_flash";

  protected TranslationPorts ports;
  protected TranslationConfig config;
  protected SecuritySetup security;
  protected WebAssets assets;
  protected string base;

  this(TranslationPorts ports, TranslationConfig config, SecuritySetup security) {
    this.ports = ports;
    this.config = config;
    this.security = security;
    this.base = consolePath;
    this.assets = new WebAssets;
  }

  void registerRoutes(URLRouter router) {
    router.get(base ~ "/assets/:file", &assets.serve);
    router.get(base ~ "/login", &loginPage);
    router.post(base ~ "/login", &login);
    router.post(base ~ "/logout", &logout);
    router.get(base ~ "/language", &switchLanguage);
    if (security.desktop !is null)
      router.get(base ~ "/enter/:key", &enterDesktop);
    router.get(base ~ "/password", &passwordPage);
    router.post(base ~ "/password", &changePassword);
    router.get(base ~ "/profile", &profile);
    router.post(base ~ "/profile", &saveProfile);
  }

  // ── cookies ───────────────────────────────────────────────────────────

  protected static bool isSecure(HTTPServerRequest req) @trusted {
    return req.tls || req.headers.get("X-Forwarded-Proto", "") == "https";
  }

  /// Cookies do not know ports, and browsers do not let HTTP replace those of HTTPS: where both are offered,
  /// HTTP has names of its own. Otherwise nobody could log in with HTTP after HTTPS.
  protected string cookieName(HTTPServerRequest req, string name) {
    return config.isDual && !isSecure(req) ? name ~ "_http" : name;
  }

  protected void setCookie(HTTPServerRequest req, HTTPServerResponse res, string name, string value, long maxAge, bool forSession = false) @trusted {
    auto c = res.setCookie(cookieName(req, name), value, base, Cookie.Encoding.raw); // the values are ASCII
    c.httpOnly = true;
    c.sameSite = Cookie.SameSite.strict;
    c.secure = isSecure(req);
    if (maxAge > 0)
      c.maxAge = maxAge;
    else if (!forSession) // delete the cookie; vibe.d does not write a Max-Age of 0
      c.expires = "Thu, 01 Jan 1970 00:00:00 GMT";
  }

  protected string cookie(HTTPServerRequest req, string name) @trusted {
    return req.cookies.get(cookieName(req, name), "");
  }

  // ── page model ────────────────────────────────────────────────────────

  /// Everything a page needs that does not depend on the caller.
  protected WebPage barePage(HTTPServerRequest req, HTTPServerResponse res, string userLanguage = "") {
    auto page = new WebPage;
    page.base = base;
    page.assets = assets.revision;
    page.path = req.requestURI;
    page.mode = security.mode;
    page.enforced = security.requireAuthentication;
    page.version_ = config.serviceVersion;
    page.storage = config.storage;
    page.service = config.mode;
    auto chosen = languageOf(cookie(req, languageCookie));
    page.lang = chosen.length ? chosen : languageOf(userLanguage).length ? languageOf(userLanguage) : currentLanguage;
    setCurrentLanguage(page.lang); // messages of the use cases

    page.csrf = cookie(req, csrfCookie);
    if (!isToken(page.csrf)) {
      page.csrf = randomToken(32);
      setCookie(req, res, csrfCookie, page.csrf, 7 * 86_400);
    }
    auto flash = cookie(req, flashCookie);
    auto bar = flash.indexOf('|');
    if (bar > 0) {
      page.flashKind = ["success", "danger", "warning", "info"].canFind(flash[0 .. bar]) ? flash[0 .. bar] : "info";
      page.flash = textOfCookie(flash[bar + 1 .. $]);
      setCookie(req, res, flashCookie, "", 0);
    }

    res.headers["Content-Language"] = page.lang;
    res.headers["Cache-Control"] = "no-store";
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Referrer-Policy"] = "same-origin";
    res.headers["Content-Security-Policy"] = "default-src 'self'; img-src 'self' data:; object-src 'none'; "
      ~ "base-uri 'none'; form-action 'self'; frame-ancestors 'none'";
    return page;
  }

  /// The token is written into the page: only its own alphabet.
  protected static bool isToken(string value) {
    import std.ascii : isAlphaNum;

    return value.length >= 32 && value.all!(c => isAlphaNum(c) || c == '-' || c == '_');
  }

  /// The caller of a request: cookie (built-in login), token of the
  /// approuter (xsuaa) or everybody (open mode).
  protected RequestContext contextOf(HTTPServerRequest req) {
    auto token = cookie(req, tokenCookie);
    if (security.desktop !is null) {
      auto own = RequestContext.local(security.defaultTenant, "console", security.desktop.user);
      if (security.desktop.accepts(token)) {
        own.authenticated = true;
        own.scopes = knownScopes.dup;
      }
      return own;
    }
    if (!security.loginEnabled)
      return security.resolve(req, "console");
    auto ctx = resolveRequestContext(token.length ? "Bearer " ~ token : "", "", "", security.defaultTenant, security.verifier);
    ctx.channel = "console";
    return ctx;
  }

  /// The page of an authenticated caller. null: the answer has been written
  /// (login or an error).
  protected WebPage pageOf(HTTPServerRequest req, HTTPServerResponse res) {
    auto ctx = contextOf(req);
    if (security.requireAuthentication && !ctx.authenticated) {
      auto page = barePage(req, res);
      if (!security.loginEnabled) { // the approuter handles the login; the desktop has none
        res.writeBody(page.t("ui.sessionEnded"), 401, "text/plain; charset=UTF-8");
        return null;
      }
      if (cookie(req, tokenCookie).length) {
        setCookie(req, res, tokenCookie, "", 0);
        setFlash(req, res, "warning", page.t("ui.sessionEnded"));
      }
      goTo(req, res, base ~ "/login");
      return null;
    }
    UserAccount account;
    if (security.hasAccounts && ctx.authenticated)
      account = ports.users.getUser(TenantId(ctx.tenantId), UserAccountId(ctx.userId));
    auto page = barePage(req, res, account.language);
    page.context = ctx;
    page.account = account;
    page.isProvider = ctx.tenantId == security.defaultTenant && security.desktop is null;
    if (!ports.tenants.isActive(page.tenantId)) {
      problem(res, page, 403, "auth.tenantSuspended");
      return null;
    }
    return page;
  }

  /// pageOf for a change: also checks the scope and the CSRF token.
  protected WebPage pageOfChange(HTTPServerRequest req, HTTPServerResponse res, string scope_ = "") {
    auto page = pageOf(req, res);
    if (page is null || (scope_.length && !allowed(res, page, scope_)))
      return null;
    if (!csrfMatches(req)) {
      problem(res, page, 403, "ui.expiredPage");
      return null;
    }
    return page;
  }

  protected bool csrfMatches(HTTPServerRequest req) @trusted {
    auto expected = cookie(req, csrfCookie);
    auto sent = req.headers.get("X-CSRF-Token", "");
    if (sent.length == 0 && isReadableForm(req))
      sent = req.form.get("_csrf", "");
    return isToken(expected) && sent == expected;
  }

  protected bool allowed(HTTPServerResponse res, WebPage page, string scope_) {
    if (page.can(scope_))
      return true;
    problem(res, page, 403, "ui.forbidden");
    return false;
  }

  /// A page with nothing but a message.
  protected void problem(HTTPServerResponse res, WebPage page, int status, string messageKey) @trusted {
    page.title = page.t(status == 500 ? "ui.failed" : status == 404 ? "ui.nothingFound" : "nav.rights");
    auto message = page.t(messageKey);
    res.statusCode = status;
    res.render!("problem.dt", page, message);
  }

  protected static bool isHtmx(HTTPServerRequest req) {
    return req.headers.get("HX-Request", "") == "true";
  }

  /// Does htmx ask for a part of the page? (Restoring the history needs all of it.)
  protected static bool wantsPart(HTTPServerRequest req) {
    return isHtmx(req) && req.headers.get("HX-History-Restore-Request", "") != "true";
  }

  /// Redirect the whole browser page, also from an htmx request.
  protected static void goTo(HTTPServerRequest req, HTTPServerResponse res, string target) {
    if (isHtmx(req)) {
      res.headers["HX-Redirect"] = target;
      res.writeBody("", 200, "text/html; charset=UTF-8");
    } else
      res.redirect(target);
  }

  /// The message is shown once, on the next page.
  protected void setFlash(HTTPServerRequest req, HTTPServerResponse res, string kind, string message) {
    import std.range : take;

    setCookie(req, res, flashCookie, kind ~ "|" ~ cookieText(message.take(300).to!string), 60);
  }

  protected void back(HTTPServerRequest req, HTTPServerResponse res, string target, string kind, string message) {
    setFlash(req, res, kind, message);
    goTo(req, res, target);
  }

  // ── login ─────────────────────────────────────────────────────────────

  void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
    if (!security.loginEnabled || contextOf(req).authenticated)
      return res.redirect(base);
    showLogin(res, barePage(req, res), "", security.defaultTenant);
  }

  protected void showLogin(HTTPServerResponse res, WebPage page, string user, string tenant) @trusted {
    page.title = page.t("ui.login");
    res.render!("login.dt", page, user, tenant);
  }

  void login(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    if (!security.loginEnabled)
      return res.redirect(base);
    auto page = barePage(req, res);
    LoginRequest r;
    r.username = req.form.get("username", "").strip;
    r.password = req.form.get("password", "");
    auto tenant = req.form.get("tenant", "").strip;
    r.tenantId = TenantId(tenant.length ? tenant : security.defaultTenant);

    void refuse(int status, string message) {
      page.flashKind = "danger";
      page.flash = message;
      res.statusCode = status;
      showLogin(res, page, r.username, r.tenantId.value);
    }

    if (!csrfMatches(req))
      return refuse(403, page.t("ui.expiredPage"));
    try {
      auto result = ports.authentication.login(r);
      setCookie(req, res, tokenCookie, result.token.accessToken, result.token.expiresIn);
      setCookie(req, res, csrfCookie, randomToken(32), 7 * 86_400);
      res.redirect(base);
    } catch (TranslationException e)
      refuse(statusOf(e.kind), localizedMessage(e));
  }

  /// Desktop: the window exchanges the key of its first address for a session.
  void enterDesktop(HTTPServerRequest req, HTTPServerResponse res) {
    auto token = security.desktop.enter(req.params["key"]);
    if (token.length == 0)
      return res.writeBody("", 403, "text/plain; charset=UTF-8");
    setCookie(req, res, tokenCookie, token, 0, true);
    res.redirect(base);
  }

  void logout(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOfChange(req, res);
    if (page is null)
      return;
    setCookie(req, res, tokenCookie, "", 0);
    back(req, res, base ~ "/login", "info", page.t("ui.loggedOut"));
  }

  /// Also stored in the profile of the built-in login.
  void switchLanguage(HTTPServerRequest req, HTTPServerResponse res) {
    auto code = req.query.get("code", "");
    if (supportedLanguages.canFind(code)) {
      setCookie(req, res, languageCookie, code, 365 * 86_400);
      auto ctx = contextOf(req);
      if (security.hasAccounts && ctx.authenticated) {
        UpdateProfileRequest r;
        r.tenantId = TenantId(ctx.tenantId);
        r.actor = UserId(ctx.userId);
        r.language = code;
        ports.authentication.updateProfile(r);
      }
    }
    res.redirect(ownPath(req.query.get("back", base)));
  }

  /// Only paths of the console: never redirect to another site.
  protected string ownPath(string target) const {
    auto own = target == base || target.startsWith(base ~ "/") || target.startsWith(base ~ "?");
    return own && !target.canFind("//") && !target.canFind('\\') && !target.any!(c => c < 0x20) ? target : base;
  }

  // ── password and profile ──────────────────────────────────────────────

  void passwordPage(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    if (page.account.isNull || !security.loginEnabled)
      return problem(res, page, 404, "ui.noPage");
    showPassword(res, page);
  }

  protected void showPassword(HTTPServerResponse res, WebPage page) @trusted {
    page.title = page.t("ui.changePassword");
    auto minLength = config.policy.minPasswordLength.to!string;
    res.render!("password.dt", page, minLength);
  }

  void changePassword(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res);
    if (page is null)
      return;
    if (page.account.isNull || !security.loginEnabled)
      return problem(res, page, 404, "ui.noPage");

    void refuse(string message) {
      page.flashKind = "danger";
      page.flash = message;
      res.statusCode = 400;
      showPassword(res, page);
    }

    auto wanted = req.form.get("newPassword", "");
    if (wanted != req.form.get("repeatPassword", ""))
      return refuse(page.t("ui.passwordsDiffer"));
    try {
      ports.authentication.changePassword(ChangePasswordRequest(page.tenantId, UserId(page.user),
          req.form.get("currentPassword", ""), wanted));
      back(req, res, base, "success", page.t("ui.passwordChanged"));
    } catch (TranslationException e)
      refuse(localizedMessage(e));
  }

  void profile(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    showProfile(res, page, page.account.displayName, page.account.email, page.account.language);
  }

  protected void showProfile(HTTPServerResponse res, WebPage page, string name, string email, string language) @trusted {
    page.title = page.t("ui.profile");
    res.render!("profile.dt", page, name, email, language);
  }

  void saveProfile(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res);
    if (page is null)
      return;
    if (page.account.isNull)
      return problem(res, page, 404, "ui.noPage");
    UpdateProfileRequest r;
    r.tenantId = page.tenantId;
    r.actor = UserId(page.user);
    auto name = req.form.get("displayName", "").strip;
    auto email = req.form.get("email", "").strip;
    auto language = req.form.get("language", page.lang);
    r.displayName = name;
    r.email = email;
    r.language = language;
    try {
      ports.authentication.updateProfile(r);
      setCookie(req, res, languageCookie, language, 365 * 86_400);
      back(req, res, base ~ "/profile", "success", catalogText(language, "ui.saved"));
    } catch (TranslationException e) {
      page.flashKind = "danger";
      page.flash = localizedMessage(e);
      res.statusCode = statusOf(e.kind);
      showProfile(res, page, name, email, language);
    }
  }
}
