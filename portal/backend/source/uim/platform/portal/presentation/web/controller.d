/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Server-side rendered web interface (Diet templates, tabler.io, htmx).
/// Session login, CSRF tokens on every form, English/German, rights-aware navigation.
module uim.platform.portal.presentation.web.controller;

import std.algorithm : canFind, filter, map, sort, startsWith, uniq;
import std.array : array;
import std.conv : to;
import std.string : strip;
import vibe.core.log : logError;
import vibe.http.common : HTTPMethod;
import vibe.http.common : Cookie;
import vibe.http.router : URLRouter;
import vibe.http.server;
import vibe.http.session;
import vibe.inet.webform : FilePart;
import uim.platform.portal.domain;
import uim.platform.portal.application;
import uim.platform.portal.infrastructure;
import uim.platform.portal.presentation.web.i18n;
import uim.platform.portal.presentation.web.page;
import uim.platform.portal.presentation.http.headers : contentDisposition;

@safe:

enum langCookie = "portal_lang";

class WebController {
  private Container c;

  this(Container c) {
    this.c = c;
  }

  void registerRoutes(URLRouter r) {
    r.get("/login", &getLogin);
    r.post("/login", &postLogin);
    r.post("/logout", &postLogout);
    r.get("/lang/:code", &getLang);

    r.get("/", secured("dashboard", &dashboard));
    // Keep authentication, access checks and navigation on the canonical home page.
    foreach (path; ["/apps/portals", "/apps/portals/"])
        r.get(path, (HTTPServerRequest req, HTTPServerResponse res) @safe { res.redirect("/"); });

    r.get("/sites", secured("sites", &listSites));
    r.get("/sites/new", secured("sites", &newSite));
    r.post("/sites", secured("sites", &createSite));
    r.get("/sites/:id", secured("sites", &editSite));
    r.post("/sites/:id", secured("sites", &updateSite));
    r.post("/sites/:id/publish", secured("sites", &publishSite));
    r.post("/sites/:id/unpublish", secured("sites", &unpublishSite));
    r.post("/sites/:id/delete", secured("sites", &deleteSite));

    r.get("/files", secured("files", &listFiles));
    r.post("/files", secured("files", &uploadFile));
    r.get("/files/:id/download", secured("files", &downloadFile));
    r.post("/files/:id/delete", secured("files", &deleteFile));

    r.get("/roles", secured("roles", &listRoles));
    r.get("/roles/new", secured("roles", &newRole));
    r.post("/roles", secured("roles", &createRole));
    r.get("/roles/:id", secured("roles", &editRole));
    r.post("/roles/:id", secured("roles", &updateRole));
    r.post("/roles/:id/delete", secured("roles", &deleteRole));

    r.get("/users", secured("users", &listUsers));
    r.get("/users/new", secured("users", &newUser));
    r.post("/users", secured("users", &createUser));
    r.get("/users/:id", secured("users", &editUser));
    r.post("/users/:id", secured("users", &updateUser));
    r.post("/users/:id/delete", secured("users", &deleteUser));

    r.get("/profile", secured("profile", &profile));
    r.post("/profile", secured("profile", &saveProfile));
  }

  // ── Error pages (registered as HTTPServerSettings.errorPageHandler) ─────────
  void errorPage(HTTPServerRequest req, HTTPServerResponse res, HTTPServerErrorInfo error) {
    auto page = anonymousPage(req);
    page.status = error.code;
    page.message = error.code == 404 ? page.t("error.notFound") : error.code == 403
      ? page.t("error.forbidden") : error.code >= 500 ? page.t("error.server") : error.message;
    page.title = page.t("error.title");
    res.render!("error.dt", page);
  }

  // ── Authentication ─────────────────────────────────────────────────────────
  private void getLogin(HTTPServerRequest req, HTTPServerResponse res) {
    Principal user;
    if (currentUser(req, res, user))
      return res.redirect("/");
    auto page = anonymousPage(req);
    if (!req.session)
      req.session = res.startSession();
    page.csrf = csrfToken(req.session);
    page.next = safeNext(req.query.get("next", "/"));
    if (req.query.get("signedout", "") == "1")
      page.ok = page.t("login.signedOut");
    page.title = page.t("login.title");
    res.render!("login.dt", page);
  }

  private void postLogin(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = anonymousPage(req);
    page.next = safeNext(req.form.get("next", "/"));
    page.username = req.form.get("username", "");
    page.title = page.t("login.title");
    if (!req.session || !checkCsrf(req)) {
      if (!req.session)
        req.session = res.startSession();
      page.csrf = csrfToken(req.session);
      page.err = page.t("error.csrf");
      res.statusCode = 400;
      return res.render!("login.dt", page);
    }
    Principal user;
    try
      user = c.auth.login(page.username, req.form.get("password", ""));
    catch (UnauthorizedException) {
      page.csrf = csrfToken(req.session);
      page.err = page.t("login.failed");
      res.statusCode = 401;
      return res.render!("login.dt", page);
    }
    // New session id after login (session fixation)
    res.terminateSession();
    auto session = res.startSession();
    session.set("uid", user.id.value);
    csrfToken(session);
    setLanguageCookie(res, user.locale);
    res.redirect(page.next);
  }

  private void postLogout(HTTPServerRequest req, HTTPServerResponse res) {
    if (req.session && checkCsrf(req))
      res.terminateSession();
    res.redirect("/login?signedout=1");
  }

  private void getLang(HTTPServerRequest req, HTTPServerResponse res) {
    Locale l;
    if (tryParseLocale(req.params["code"], l))
      setLanguageCookie(res, cast(string) l);
    res.redirect(safeNext(req.query.get("next", "/")));
  }

  // ── Dashboard ──────────────────────────────────────────────────────────────
  private void dashboard(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.title = page.t("dashboard.title");
    if (page.can(Right.sitesRead)) {
      auto sites = c.sites.list(page.user);
      page.siteCount = sites.length;
      page.publishedCount = sites.filter!(s => s.isPublished).array.length;
      sites.sort!((a, b) => a.updatedAt > b.updatedAt);
      page.sites = sites.length > 5 ? sites[0 .. 5] : sites;
    }
    if (page.can(Right.usersRead))
      page.userCount = c.users.list(page.user).length;
    if (page.can(Right.rolesRead))
      page.roleCount = c.roles.list(page.user).length;
    res.render!("dashboard.dt", page);
  }

  // ── Sites ──────────────────────────────────────────────────────────────────
  private void listSites(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.sites = c.sites.list(page.user);
    page.title = page.t("sites.title");
    res.render!("sites.dt", page);
  }

  private void newSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.user.require(Right.sitesWrite);
    page.isNew = true;
    page.site.defaultLocale = page.lang;
    renderSiteForm(res, page);
  }

  private void createSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto input = siteInput(req);
    Site created;
    if (attempt(page, { created = c.sites.create(page.user, input); }))
      return done(req, res, page.t("common.saved"), "/sites");
    page.isNew = true;
    page.site = Site(SiteId.init, input.name, input.slug, input.description);
    page.site.defaultLocale = input.defaultLocale;
    res.statusCode = 422;
    renderSiteForm(res, page);
  }

  private void editSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.site = c.sites.get(page.user, SiteId(req.params["id"]));
    renderSiteForm(res, page);
  }

  private void updateSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto id = SiteId(req.params["id"]);
    auto input = siteInput(req);
    if (attempt(page, { c.sites.update(page.user, id, input); }))
      return done(req, res, page.t("common.saved"), "/sites");
    page.site = c.sites.get(page.user, id);
    page.site.name = input.name;
    page.site.slug = input.slug;
    page.site.description = input.description;
    res.statusCode = 422;
    renderSiteForm(res, page);
  }

  private void publishSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    if (attempt(page, { c.sites.publish(page.user, SiteId(req.params["id"])); }))
      return done(req, res, page.t("sites.published"), "/sites");
    failed(req, res, page.err, "/sites");
  }

  private void unpublishSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    if (attempt(page, { c.sites.unpublish(page.user, SiteId(req.params["id"])); }))
      return done(req, res, page.t("sites.unpublished"), "/sites");
    failed(req, res, page.err, "/sites");
  }

  private void deleteSite(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    c.sites.remove(page.user, SiteId(req.params["id"]));
    done(req, res, page.t("common.deleted"), "/sites");
  }

  private void renderSiteForm(HTTPServerResponse res, ref Page page) {
    page.title = page.t(page.isNew ? "sites.new" : "sites.edit");
    res.render!("site_form.dt", page);
  }

  private SiteInput siteInput(HTTPServerRequest req) {
    return SiteInput(req.form.get("name", ""), req.form.get("slug", ""),
      req.form.get("description", ""), req.form.get("defaultLocale", "en"));
  }

  // ── Files ──────────────────────────────────────────────────────────────────
  private void listFiles(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    renderFiles(req, res, page);
  }

  private void renderFiles(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto all = c.files.list(page.user);
    page.folders = all.map!(f => f.folder).filter!(f => f.length > 0).array.sort.uniq.array;
    page.folder = req.query.get("folder", "");
    try
      page.files = page.folder.length ? c.files.list(page.user, page.folder) : all;
    catch (ValidationException) {
      page.folder = "";
      page.files = all;
    }
    page.storage = c.files.stats(page.user);
    page.title = page.t("files.title");
    res.render!("files.dt", page);
  }

  private void uploadFile(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.user.require(Right.filesWrite);
    auto part = req.files.get("file", FilePart.init);
    if (part.tempPath.empty || part.filename.name.length == 0)
      return failed(req, res, page.t("error.fileMissing"), "/files");
    auto content = () @trusted {
      import std.file : read;

      return cast(const(ubyte)[]) read(part.tempPath.toString);
    }();
    auto upload = FileUpload(part.filename.name, req.form.get("folder", ""),
      part.headers.get("Content-Type", ""), content);
    if (attempt(page, { c.files.upload(page.user, upload); }))
      return done(req, res, page.t("files.uploadedOk"), "/files" ~ folderQuery(upload.folder));
    failed(req, res, page.err, "/files");
  }

  private void downloadFile(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    ubyte[] content;
    auto f = c.files.download(page.user, FileId(req.params["id"]), content);
    res.headers["Content-Disposition"] = contentDisposition(f.name);
    res.headers["Content-Security-Policy"] = "sandbox; default-src 'none'";
    res.headers["Cache-Control"] = "private, no-store";
    res.writeBody(content, f.contentType);
  }

  private void deleteFile(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    c.files.remove(page.user, FileId(req.params["id"]));
    done(req, res, page.t("common.deleted"), "/files");
  }

  // ── Roles & rights ─────────────────────────────────────────────────────────
  private void listRoles(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.roles = c.roles.list(page.user);
    if (page.can(Right.usersRead))
      foreach (u; c.users.list(page.user))
        foreach (rid; u.roleIds)
          page.roleUserCounts[rid.value]++;
    page.title = page.t("roles.title");
    res.render!("roles.dt", page);
  }

  private void newRole(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.user.require(Right.rolesWrite);
    page.isNew = true;
    renderRoleForm(res, page);
  }

  private void createRole(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto input = roleInput(req);
    if (attempt(page, { c.roles.create(page.user, input); }))
      return done(req, res, page.t("common.saved"), "/roles");
    page.isNew = true;
    page.role = Role(RoleId.init, input.name, input.description, input.rights);
    res.statusCode = 422;
    renderRoleForm(res, page);
  }

  private void editRole(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.role = c.roles.get(page.user, RoleId(req.params["id"]));
    renderRoleForm(res, page);
  }

  private void updateRole(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto id = RoleId(req.params["id"]);
    auto input = roleInput(req);
    if (attempt(page, { c.roles.update(page.user, id, input); }))
      return done(req, res, page.t("common.saved"), "/roles");
    page.role = c.roles.get(page.user, id);
    page.role.name = input.name;
    page.role.description = input.description;
    page.role.rights = input.rights;
    res.statusCode = 422;
    renderRoleForm(res, page);
  }

  private void deleteRole(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    if (attempt(page, { c.roles.remove(page.user, RoleId(req.params["id"])); }))
      return done(req, res, page.t("common.deleted"), "/roles");
    failed(req, res, page.err, "/roles");
  }

  private void renderRoleForm(HTTPServerResponse res, ref Page page) {
    page.title = page.t(page.isNew ? "roles.new" : "roles.edit");
    res.render!("role_form.dt", page);
  }

  private RoleInput roleInput(HTTPServerRequest req) {
    Right[] rights;
    foreach (s; req.form.getAll("rights")) {
      Right r;
      if (tryParseRight(s, r))
        rights ~= r;
    }
    return RoleInput(req.form.get("name", ""), req.form.get("description", ""), rights);
  }

  // ── Users ──────────────────────────────────────────────────────────────────
  private void listUsers(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.users = c.users.list(page.user);
    if (page.can(Right.rolesRead))
      page.roles = c.roles.list(page.user);
    page.title = page.t("users.title");
    res.render!("users.dt", page);
  }

  private void newUser(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.user.require(Right.usersWrite);
    page.isNew = true;
    page.editUser.locale = page.lang;
    renderUserForm(res, page);
  }

  private void createUser(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto input = userInput(req);
    if (attempt(page, { c.users.create(page.user, input); }))
      return done(req, res, page.t("common.saved"), "/users");
    page.isNew = true;
    page.editUser = User(UserId.init, input.username, input.displayName, input.email, "", input.roleIds, input.locale, input.active);
    res.statusCode = 422;
    renderUserForm(res, page);
  }

  private void editUser(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.editUser = c.users.get(page.user, UserId(req.params["id"]));
    renderUserForm(res, page);
  }

  private void updateUser(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto id = UserId(req.params["id"]);
    auto input = userInput(req);
    if (attempt(page, { c.users.update(page.user, id, input); }))
      return done(req, res, page.t("common.saved"), "/users");
    page.editUser = c.users.get(page.user, id);
    page.editUser.username = input.username;
    page.editUser.displayName = input.displayName;
    page.editUser.email = input.email;
    page.editUser.roleIds = input.roleIds;
    page.editUser.active = input.active;
    res.statusCode = 422;
    renderUserForm(res, page);
  }

  private void deleteUser(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    if (attempt(page, { c.users.remove(page.user, UserId(req.params["id"])); }))
      return done(req, res, page.t("common.deleted"), "/users");
    failed(req, res, page.err, "/users");
  }

  private void renderUserForm(HTTPServerResponse res, ref Page page) {
    page.roles = c.repos.roles.all; // names for the checkboxes; assignment is checked by the use case
    page.roles.sort!((a, b) => a.system != b.system ? a.system : a.name < b.name);
    page.title = page.t(page.isNew ? "users.new" : "users.edit");
    res.render!("user_form.dt", page);
  }

  private UserInput userInput(HTTPServerRequest req) {
    auto roleIds = req.form.getAll("roles").map!(s => RoleId(s)).array;
    return UserInput(req.form.get("username", ""), req.form.get("displayName", ""),
      req.form.get("email", ""), req.form.get("password", ""), roleIds,
      req.form.get("locale", "en"), req.form.get("active", "") == "on");
  }

  // ── Profile ────────────────────────────────────────────────────────────────
  private void profile(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    page.editUser = c.repos.users.all.filter!(u => u.id == page.user.id).front;
    page.title = page.t("profile.title");
    res.render!("profile.dt", page);
  }

  private void saveProfile(HTTPServerRequest req, HTTPServerResponse res, ref Page page) {
    auto input = ProfileInput(req.form.get("displayName", ""), req.form.get("email", ""),
      req.form.get("locale", ""), req.form.get("currentPassword", ""), req.form.get("newPassword", ""));
    User saved;
    if (attempt(page, { saved = c.users.updateProfile(page.user, input); })) {
      setLanguageCookie(res, saved.locale);
      page.tr = Translator(resolveLocale(saved.locale, "", "", "en"));
      return done(req, res, page.t("common.saved"), "/profile");
    }
    page.editUser = c.repos.users.all.filter!(u => u.id == page.user.id).front;
    page.editUser.displayName = input.displayName;
    page.editUser.email = input.email;
    res.statusCode = 422;
    page.title = page.t("profile.title");
    res.render!("profile.dt", page);
  }

  // ── Plumbing ───────────────────────────────────────────────────────────────
  private alias Handler = void delegate(HTTPServerRequest, HTTPServerResponse, ref Page) @safe;

  /// Require a signed-in user, check the CSRF token of POSTs, build the shell
  /// model and map business exceptions to error pages.
  private HTTPServerRequestDelegate secured(string active, Handler handler) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
      Principal user;
      if (!currentUser(req, res, user)) {
        if (req.method == HTTPMethod.GET)
          return res.redirect("/login?next=" ~ urlEncode(req.requestURI));
        return res.redirect("/login");
      }
      auto page = shellPage(req, user, active);
      if (req.method == HTTPMethod.POST && !checkCsrf(req))
        return failed(req, res, page.t("error.csrf"), "/");
      try
        handler(req, res, page);
      catch (PortalException e) {
        res.statusCode = e.status;
        page.status = e.status;
        page.message = page.t(e.key.length ? e.key : "error.server");
        page.title = page.t("error.title");
        res.render!("error.dt", page);
      }
    };
  }

  /// Run a use case; business errors go to `page.err` (translated) and return false.
  /// 403 and 404 propagate to the error page.
  private bool attempt(ref Page page, scope void delegate() @safe action) {
    try {
      action();
      return true;
    }
    catch (ForbiddenException e)
      throw e;
    catch (NotFoundException e)
      throw e;
    catch (PortalException e) {
      page.err = page.t(e.key.length ? e.key : "error.validation");
      return false;
    }
  }

  private void done(HTTPServerRequest req, HTTPServerResponse res, string message, string target) {
    req.session.set("flash.ok", message);
    res.redirect(target);
  }

  private void failed(HTTPServerRequest req, HTTPServerResponse res, string message, string target) {
    if (req.session)
      req.session.set("flash.err", message);
    res.redirect(target);
  }

  private bool currentUser(HTTPServerRequest req, HTTPServerResponse res, out Principal user) {
    if (!req.session)
      return false;
    auto uid = req.session.get!string("uid", "");
    if (uid.length == 0)
      return false;
    try {
      user = c.auth.principalOf(UserId(uid));
      return true;
    }
    catch (UnauthorizedException) {
      res.terminateSession(); // deactivated or deleted meanwhile
      return false;
    }
  }

  private Translator translator(HTTPServerRequest req, string userLocale) {
    return Translator(resolveLocale(req.cookies.get(langCookie, ""), userLocale,
        req.headers.get("Accept-Language", ""), c.config.defaultLocale));
  }

  private Page anonymousPage(HTTPServerRequest req) {
    Page page;
    page.serviceName = c.config.serviceName;
    page.tr = translator(req, "");
    page.path = req.requestURI;
    return page;
  }

  private Page shellPage(HTTPServerRequest req, Principal user, string active) {
    Page page;
    page.serviceName = c.config.serviceName;
    page.user = user;
    page.active = active;
    page.tr = translator(req, user.locale);
    page.path = req.requestURI;
    page.csrf = csrfToken(req.session);
    page.ok = req.session.get!string("flash.ok", "");
    page.err = req.session.get!string("flash.err", "");
    if (page.ok.length)
      req.session.remove("flash.ok");
    if (page.err.length)
      req.session.remove("flash.err");

    if (user.can(Right.dashboardView))
      page.mainNav ~= NavItem("dashboard", "/", "ti-layout-dashboard");
    if (user.can(Right.sitesRead))
      page.mainNav ~= NavItem("sites", "/sites", "ti-world");
    if (user.can(Right.filesRead))
      page.mainNav ~= NavItem("files", "/files", "ti-folder");
    if (user.can(Right.rolesRead))
      page.adminNav ~= NavItem("roles", "/roles", "ti-shield-lock");
    if (user.can(Right.usersRead))
      page.adminNav ~= NavItem("users", "/users", "ti-users");

    if (user.can(Right.filesRead)) {
      auto files = c.files.list(user);
      page.recentFiles = files.length > 5 ? files[0 .. 5] : files;
      page.storage = c.files.stats(user);
    }
    return page;
  }

  private void setLanguageCookie(HTTPServerResponse res, string code) {
    auto cookie = res.setCookie(langCookie, code, "/");
    cookie.maxAge = 365 * 24 * 3600;
    cookie.sameSite = Cookie.SameSite.lax;
    cookie.httpOnly = true;
    cookie.secure = c.config.tls;
  }
}

/// The CSRF token of the session (created on first use).
string csrfToken(Session session) {
  string token = session.get!string("csrf", "");
  if (token.length == 0) {
    token = randomToken();
    session.set("csrf", token);
  }
  return token;
}

/// Compare the form field `_csrf` (or header X-CSRF-Token) with the session token.
bool checkCsrf(HTTPServerRequest req) {
  if (!req.session)
    return false;
  auto expected = req.session.get!string("csrf", "");
  auto given = req.form.get("_csrf", req.headers.get("X-CSRF-Token", ""));
  return expected.length > 0 && constantTimeEquals(cast(const(ubyte)[]) expected, cast(const(ubyte)[]) given);
}

/// Only local paths ("/x", not "//host" or "http://…") are allowed as redirect targets.
string safeNext(string next) pure {
  if (next.length == 0 || next[0] != '/' || next.startsWith("//") || next.startsWith("/\\") || next.canFind("\n") || next.canFind("\r"))
    return "/";
  return next;
}

private string folderQuery(string folder) {
  import uim.platform.portal.domain.services.validators : normalizeFolder;

  try {
    auto f = normalizeFolder(folder);
    return f.length ? "?folder=" ~ urlEncode(f) : "";
  }
  catch (Exception)
    return "";
}

private string urlEncode(string s) @trusted {
  import std.uri : encodeComponent;

  return encodeComponent(s);
}

///
unittest {
  assert(safeNext("/sites?x=1") == "/sites?x=1");
  assert(safeNext("//evil.example") == "/");
  assert(safeNext("https://evil.example") == "/");
  assert(safeNext("/\\evil") == "/");
  assert(safeNext("") == "/");
}
