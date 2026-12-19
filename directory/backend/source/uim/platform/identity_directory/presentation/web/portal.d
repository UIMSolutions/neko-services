/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Self-service web interface (tabler.io + htmx, Diet templates in views/web_*.dt),
/// English and German.
///
///   GET  {base}/                     dashboard
///   GET  {base}/login, POST          sign-in (directory users of the tenant)
///   POST {base}/logout               sign-out
///   GET  {base}/profile              profile (read-only)
///   GET  {base}/settings, POST       language, theme, sidebars (cookies)
///   GET  {base}/password, POST       change password (policy + history)
///   GET  {base}/notifications        all notifications; POST …/read marks them read
///   GET  {base}/notifications/bell   header bell (htmx partial, polled)
///   GET  {base}/search?q=            search page; GET …/suggest  header dropdown (htmx)
///   GET  {base}/help                 help
///   GET  {base}/lang/{en|de}?back=   switch the language
///   GET  {base}/assets/web.{css,js}  layout styles and sidebar / theme script
///
/// Requires HTTPServerSettings.sessionStore (see app.d). Session cookies are
/// HttpOnly and SameSite=Strict; every POST additionally carries a CSRF token.
module neko.services.directory.presentation.web.portal;

import std.algorithm : canFind, startsWith;
import std.array : array;
import std.conv : to;
import std.datetime.systime : Clock;
import std.string : strip;
import vibe.http.common : Cookie, HTTPMethod;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import vibe.http.status : HTTPStatus;
import vibe.textfilter.urlencode : urlEncode;
import neko.services.directory.ports.usecases.web_portal;
import neko.services.directory.presentation.web.i18n;
import neko.services.directory.presentation.web.page;

@safe:

struct WebPortalOptions {
  string basePath = "/ui";
  string defaultTenant = "default";
  /// Show the tenant field on the sign-in page.
  bool askTenant = false;
  /// Sign out after this many minutes without a request.
  int sessionIdleMinutes = 30;
  /// Mark cookies Secure (set when served over HTTPS / behind a TLS proxy).
  bool secureCookies = false;
  /// Link to the Fiori administration in the navigation ("" = hidden).
  string fioriUrl = "/index.html";
  /// Take the client address for the audit log from X-Forwarded-For
  /// (only behind a proxy that sets it, e.g. the approuter).
  bool trustForwardedFor = false;
}

class WebPortalController {
  protected IWebPortalService portal;
  protected WebPortalOptions options;

  enum notificationLimit = 50;
  enum menuNotifications = 6;
  enum suggestLimit = 8;
  enum searchLimit = 100;

  this(IWebPortalService portal, WebPortalOptions options = WebPortalOptions.init) {
    this.portal = portal;
    this.options = options;
    if (this.options.basePath.length > 1 && this.options.basePath[$ - 1] == '/')
      this.options.basePath = this.options.basePath[0 .. $ - 1];
  }

  /// Register before catch-all routes such as the Fiori FrontendController.
  void registerRoutes(URLRouter router) {
    auto b = options.basePath;
    router.get(b, &toDashboard);
    router.get(b ~ "/", &dashboard);
    router.get(b ~ "/login", &loginForm);
    router.post(b ~ "/login", &login);
    router.post(b ~ "/logout", &logout);
    router.get(b ~ "/profile", &profile);
    router.get(b ~ "/settings", &settingsForm);
    router.post(b ~ "/settings", &saveSettings);
    router.get(b ~ "/password", &passwordForm);
    router.post(b ~ "/password", &changePassword);
    router.get(b ~ "/notifications", &notificationsPage);
    router.get(b ~ "/notifications/bell", &bell);
    router.post(b ~ "/notifications/read", &markRead);
    router.get(b ~ "/search", &searchPage);
    router.get(b ~ "/search/suggest", &suggest);
    router.get(b ~ "/help", &help);
    router.get(b ~ "/lang/:code", &switchLanguage);
    import offline_web_assets : registerOfflineWebAssets;
    registerOfflineWebAssets(router, b ~ "/assets");
    router.get(b ~ "/assets/web.css", &css);
    router.get(b ~ "/assets/web.js", &js);
    router.any(b ~ "/*", &notFound);
  }

  // ── pages ─────────────────────────────────────────────────────────────

  void toDashboard(HTTPServerRequest req, HTTPServerResponse res) {
    res.redirect(options.basePath ~ "/");
  }

  void dashboard(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "dashboard", "dashboard.title"))
      return;
    res.render!("web_dashboard.dt", page);
  }

  void profile(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "profile", "profile.title"))
      return;
    res.render!("web_profile.dt", page);
  }

  void settingsForm(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "settings", "settings.title"))
      return;
    if (req.query.get("saved") == "1")
      page.ok = page.t("settings.saved");
    res.render!("web_settings.dt", page);
  }

  void saveSettings(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "settings", "settings.title") || !checkCsrf(req, res, page))
      return;
    auto language = req.form.get("language", "");
    if (isWebLanguage(language))
      setPreference(res, "ui_lang", language);
    auto theme = req.form.get("theme", "auto");
    setPreference(res, "ui_theme", ["light", "dark", "auto"].canFind(theme) ? theme : "auto");
    setPreference(res, "ui_left", req.form.get("leftCollapsed", "") == "1" ? "1" : "0");
    setPreference(res, "ui_right", req.form.get("rightOpen", "") == "1" ? "1" : "0");
    res.redirect(options.basePath ~ "/settings?saved=1", HTTPStatus.seeOther);
  }

  void passwordForm(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "password", "password.title"))
      return;
    res.render!("web_password.dt", page);
  }

  void changePassword(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "password", "password.title") || !checkCsrf(req, res, page))
      return;
    auto current = req.form.get("current", "");
    auto next = req.form.get("password", "");
    auto confirm = req.form.get("confirm", "");

    if (current.length == 0 || next.length == 0 || confirm.length == 0)
      page.err = page.t("password.required");
    else if (next != confirm)
      page.err = page.t("password.mismatch");
    else if (next == current)
      page.err = page.t("password.same");
    else {
      auto outcome = portal.changePassword(page.user.tenant, page.user.id, current, next);
      if (outcome.ok) {
        // Changing the password ends this session: sign in again with the new one.
        res.terminateSession();
        res.redirect(options.basePath ~ "/login?notice=passwordChanged", HTTPStatus.seeOther);
        return;
      }
      if (outcome.code == 401)
        page.err = page.t("password.wrongCurrent");
      else {
        page.err = page.t("password.rejected");
        page.errDetail = outcome.message;
      }
    }
    res.statusCode = HTTPStatus.unprocessableEntity;
    res.render!("web_password.dt", page);
  }

  void notificationsPage(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "notifications", "notifications.title"))
      return;
    auto all = portal.notifications(page.user.tenant, page.user.id, notificationLimit);
    res.render!("web_notifications.dt", page, all);
  }

  /// Header bell (htmx partial): badge and dropdown, refreshed every minute.
  void bell(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "", ""))
      return;
    res.render!("web_bell.dt", page);
  }

  void markRead(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "", "") || !checkCsrf(req, res, page))
      return;
    auto newest = page.notifications.length ? page.notifications[0].at : Clock.currStdTime;
    req.session.set("seen", newest.to!string);
    page.seenUntil = newest;
    if (isHtmx(req))
      res.render!("web_bell.dt", page);
    else
      res.redirect(safeBack(req.form.get("back", "")), HTTPStatus.seeOther);
  }

  void searchPage(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "search", "search.title"))
      return;
    page.searchQuery = req.query.get("q", "").strip;
    auto hits = page.searchQuery.length >= 2 ? portal.search(page.user.tenant, page.searchQuery, searchLimit) : null;
    res.render!("web_search.dt", page, hits);
  }

  /// Header search dropdown (htmx partial).
  void suggest(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "", ""))
      return;
    page.searchQuery = req.query.get("q", "").strip;
    auto hits = page.searchQuery.length >= 2 ? portal.search(page.user.tenant, page.searchQuery, suggestLimit) : null;
    res.render!("web_suggest.dt", page, hits);
  }

  void help(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "help", "help.title"))
      return;
    res.render!("web_help.dt", page);
  }

  void switchLanguage(HTTPServerRequest req, HTTPServerResponse res) {
    auto code = req.params.get("code", "");
    if (isWebLanguage(code))
      setPreference(res, "ui_lang", code);
    res.redirect(safeBack(req.query.get("back", "")));
  }

  void notFound(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page = basePage(req, "", "error.title");
    page.user = currentUser(req);
    if (page.signedIn)
      loadLayoutData(req, page);
    page.err = page.t("error.notFound");
    res.statusCode = HTTPStatus.notFound;
    if (page.signedIn)
      res.render!("web_error.dt", page);
    else
      res.render!("web_error_public.dt", page);
  }

  // ── sign-in / sign-out ────────────────────────────────────────────────

  void loginForm(HTTPServerRequest req, HTTPServerResponse res) {
    if (!currentUser(req).isNull) {
      res.redirect(options.basePath ~ "/");
      return;
    }
    auto page = basePage(req, "login", "login.title");
    switch (req.query.get("notice", "")) {
    case "loggedOut":
      page.ok = page.t("login.loggedOut");
      break;
    case "expired":
      page.ok = page.t("login.expired");
      break;
    case "passwordChanged":
      page.ok = page.t("login.passwordChanged");
      break;
    default:
    }
    renderLogin(res, page, "", req.query.get("next", ""));
  }

  void login(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = basePage(req, "login", "login.title");
    auto tenant = options.askTenant ? req.form.get("tenant", "").strip : "";
    if (tenant.length == 0)
      tenant = options.defaultTenant;
    auto userName = req.form.get("user", "").strip;
    auto password = req.form.get("password", "");
    auto next = req.form.get("next", "");

    WebAccount account;
    auto outcome = userName.length && password.length
      ? portal.signIn(tenant, userName, password, clientAddress(req), account)
      : WebOutcome.failure(401, "");
    if (!outcome.ok) {
      page.err = page.t("login.failed");
      res.statusCode = HTTPStatus.unauthorized;
      renderLogin(res, page, userName, next);
      return;
    }

    // New session id on sign-in (no session fixation).
    if (req.session)
      res.terminateSession();
    auto session = res.startSession(options.basePath, cookieOptions());
    session.set("uid", account.id);
    session.set("tenant", account.tenant);
    session.set("csrf", newToken());
    session.set("seen", "0");
    session.set("lastSeen", Clock.currStdTime.to!string);

    // The preferred language of the account applies unless the browser has chosen one.
    if (req.cookies.get("ui_lang", "").length == 0 && isWebLanguage(account.preferredLanguage))
      setPreference(res, "ui_lang", account.preferredLanguage);

    res.redirect(account.mustChangePassword ? options.basePath ~ "/password" : safeBack(next), HTTPStatus.seeOther);
  }

  void logout(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    if (!signedInPage(req, res, page, "", "") || !checkCsrf(req, res, page))
      return;
    res.terminateSession();
    res.redirect(options.basePath ~ "/login?notice=loggedOut", HTTPStatus.seeOther);
  }

  // ── assets (compiled into the binary) ─────────────────────────────────

  void css(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Cache-Control"] = "public, max-age=3600";
    res.writeBody(import("ui/web.css"), "text/css; charset=UTF-8");
  }

  void js(HTTPServerRequest req, HTTPServerResponse res) {
    res.headers["Cache-Control"] = "public, max-age=3600";
    res.writeBody(import("ui/web.js"), "application/javascript; charset=UTF-8");
  }

  // ── helpers ───────────────────────────────────────────────────────────

  protected void renderLogin(HTTPServerResponse res, ref WebPage page, string userName, string next) {
    bool askTenant = options.askTenant;
    res.render!("web_login.dt", page, userName, next, askTenant);
  }

  protected WebPage basePage(HTTPServerRequest req, string active, string titleKey) {
    WebPage page;
    page.prefs = preferences(req);
    page.tr = Translator(page.prefs.language);
    page.base = options.basePath;
    page.fioriUrl = options.fioriUrl;
    page.active = active;
    page.title = titleKey.length ? page.t(titleKey) : "";
    page.returnPath = req.requestURI;
    return page;
  }

  /// Page of a signed-in user; otherwise redirects to the sign-in page and returns false.
  /// Users whose password must be changed only reach the password page and help.
  protected bool signedInPage(HTTPServerRequest req, HTTPServerResponse res, out WebPage page,
    string active, string titleKey) {
    page = basePage(req, active, titleKey);
    bool expired;
    page.user = currentUser(req, expired);
    if (page.user.isNull) {
      if (req.session)
        res.terminateSession();
      auto target = options.basePath ~ "/login?" ~ (expired ? "notice=expired&" : "")
        ~ "next=" ~ urlEncode(req.method == HTTPMethod.GET && !isHtmx(req) ? req.requestURI : options.basePath ~ "/");
      if (isHtmx(req)) {
        res.headers["HX-Redirect"] = target;
        res.writeVoidBody();
      } else
        res.redirect(target);
      return false;
    }
    if (page.user.mustChangePassword && !["password", "help", ""].canFind(active)) {
      res.redirect(options.basePath ~ "/password");
      return false;
    }
    req.session.set("lastSeen", Clock.currStdTime.to!string);
    loadLayoutData(req, page);
    return true;
  }

  protected void loadLayoutData(HTTPServerRequest req, ref WebPage page) {
    page.csrf = req.session.get!string("csrf");
    page.seenUntil = req.session.get!string("seen", "0").to!long;
    page.notifications = portal.notifications(page.user.tenant, page.user.id, menuNotifications);
    if (page.user.mustChangePassword && page.active == "password")
      page.err = page.t("password.mustChange");
  }

  /// The signed-in user, or WebAccount.init (no session, idle timeout, user deleted, not active).
  protected WebAccount currentUser(HTTPServerRequest req) {
    bool expired;
    return currentUser(req, expired);
  }

  /// ditto; `expired` tells an idle timeout apart from "not signed in".
  protected WebAccount currentUser(HTTPServerRequest req, out bool expired) {
    if (!req.session)
      return WebAccount.init;
    auto lastSeen = req.session.get!string("lastSeen", "0").to!long;
    auto idle = (Clock.currStdTime - lastSeen) / 10_000_000;
    if (options.sessionIdleMinutes > 0 && idle > options.sessionIdleMinutes * 60L) {
      expired = true;
      return WebAccount.init;
    }
    auto account = portal.account(req.session.get!string("tenant"), req.session.get!string("uid"));
    // Locked or deactivated by an administrator: the session ends with the next request.
    return account.status == "active" ? account : WebAccount.init;
  }

  protected bool checkCsrf(HTTPServerRequest req, HTTPServerResponse res, ref WebPage page) {
    auto sent = req.form.get("_csrf", req.headers.get("X-CSRF-Token", ""));
    if (page.csrf.length && constantTimeEquals(sent, page.csrf))
      return true;
    page.err = page.t("error.forbidden");
    res.statusCode = HTTPStatus.forbidden;
    res.render!("web_error.dt", page);
    return false;
  }

  protected WebPreferences preferences(HTTPServerRequest req) {
    WebPreferences p;
    auto language = req.cookies.get("ui_lang", "");
    p.language = isWebLanguage(language) ? language : languageFromAcceptHeader(req.headers.get("Accept-Language", ""));
    auto theme = req.cookies.get("ui_theme", "auto");
    p.theme = ["light", "dark", "auto"].canFind(theme) ? theme : "auto";
    p.leftCollapsed = req.cookies.get("ui_left", "0") == "1";
    p.rightOpen = req.cookies.get("ui_right", "1") == "1";
    return p;
  }

  /// Preference cookie for one year; readable by web.js (not HttpOnly).
  protected void setPreference(HTTPServerResponse res, string name, string value) {
    auto cookie = res.setCookie(name, value, options.basePath);
    cookie.maxAge = 365 * 24 * 3600;
    cookie.sameSite = Cookie.SameSite.lax;
    cookie.secure = options.secureCookies;
  }

  protected auto cookieOptions() {
    import vibe.http.server : SessionOption;

    return SessionOption.httpOnly | (options.secureCookies ? SessionOption.secure : SessionOption.noSecure);
  }

  /// Only local paths below the base path (no open redirects).
  protected string safeBack(string target) {
    auto b = options.basePath;
    if (target.length && (target == b || target.startsWith(b ~ "/")) && !target.startsWith("//")
      && !target.canFind("\\") && !target.startsWith(b ~ "/lang/"))
      return target;
    return b ~ "/";
  }

  protected static bool isHtmx(HTTPServerRequest req) {
    return req.headers.get("HX-Request", "") == "true";
  }

  protected string clientAddress(HTTPServerRequest req) {
    auto forwarded = options.trustForwardedFor ? req.headers.get("X-Forwarded-For", "") : "";
    if (forwarded.length) {
      import std.string : indexOf;

      auto comma = forwarded.indexOf(',');
      return (comma >= 0 ? forwarded[0 .. comma] : forwarded).strip;
    }
    return req.clientAddress.toAddressString;
  }

  protected static string newToken() @trusted {
    import std.base64 : Base64URLNoPadding;
    import std.stdio : File;
    import std.random : uniform;

    ubyte[24] bytes;
    try {
      auto f = File("/dev/urandom", "rb");
      f.rawRead(bytes[]);
    } catch (Exception) {
      foreach (ref b; bytes)
        b = cast(ubyte) uniform(0, 256);
    }
    return Base64URLNoPadding.encode(bytes[]).idup;
  }

  protected static bool constantTimeEquals(string a, string b) {
    if (a.length != b.length)
      return false;
    ubyte diff;
    foreach (i; 0 .. a.length)
      diff |= a[i] ^ b[i];
    return diff == 0;
  }
}
