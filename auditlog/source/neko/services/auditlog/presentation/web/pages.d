/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.web.pages;

import std.string : lineSplitter;
import std.uri : encodeComponent;
import vibe.http.common : Cookie;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.rest;
import neko.services.auditlog.presentation.web;

@safe:

/// The server-rendered pages. GET shows a page; changes come from htmx and get the new content back.
final class WebPages {
  private enum size_t pageSize = 50;
  private AuditLogPorts ports;
  private const AuditLogConfig config;
  private string mode;
  private string localToken;
  private string downloadDir;

  /// The desktop passes its start-up token, and a directory for downloads, which the WebView cannot do.
  this(AuditLogPorts ports, const AuditLogConfig config, string mode, string localToken = "", string downloadDir = "") {
    this.downloadDir = downloadDir;
    this.ports = ports;
    this.config = config;
    this.mode = mode;
    this.localToken = localToken;
  }

  void registerRoutes(URLRouter r) {
    r.get("/login", &showLogin);
    r.post("/login", &login);
    r.post("/language", &chooseLanguage);
    if (localToken.length)
      r.get("/desktop/start", &startDesktop);
    r.post("/logout", page("", "", &logout));
    r.get("/", page("Overview", "/", &overview));
    r.get("/logs", page("Audit log", "/logs", &logs));
    r.get("/security-events", page("Security events", "/security-events", &securityEvents));
    r.get("/data-access", page("Data access", "/data-access", &dataAccess));
    r.get("/config-changes", page("Configuration changes", "/config-changes", &configChanges));
    r.get("/details/:collection/:id", page("Details", "", &details));
    r.get("/retention", page("Retention", "/retention", &retention));
    r.post("/retention", page("Retention", "/retention", &createPolicy));
    r.post("/retention/run", page("Retention", "/retention", &runRetention));
    r.delete_("/retention/:id", page("Retention", "/retention", &deletePolicy));
    r.get("/settings", page("Audit settings", "/settings", &settings));
    r.post("/settings", page("Audit settings", "/settings", &saveSettings));
    r.get("/data", page("Import, export, backup", "/data", &data));
    r.get("/data/export", page("Import, export, backup", "/data", &exportData));
    r.post("/data/import", page("Import, export, backup", "/data", &importData));
    r.get("/data/backup", page("Import, export, backup", "/data", &backup));
    r.post("/data/restore", page("Import, export, backup", "/data", &restore));
    r.get("/users", page("Users and roles", "/users", &users));
    r.post("/users", page("Users and roles", "/users", &createUser));
    r.post("/users/:id/active", page("Users and roles", "/users", &switchUser));
    r.delete_("/users/:id", page("Users and roles", "/users", &deleteUser));
    r.post("/roles", page("Users and roles", "/users", &createRole));
    r.delete_("/roles/:name", page("Users and roles", "/users", &deleteRole));
    r.get("/tenants", page("Tenants", "/tenants", &tenants));
    r.post("/tenants", page("Tenants", "/tenants", &createTenant));
    r.post("/tenants/:id/active", page("Tenants", "/tenants", &switchTenant));
    r.get("/profile", page("Profile", "/profile", &profile));
    r.post("/profile/password", page("Profile", "/profile", &changePassword));
  }

  // ── Frame of all pages ────────────────────────────────────────────────

  private alias PageHandler = void delegate(HTTPServerRequest, HTTPServerResponse, AuditLogPorts, View) @safe;

  /// Requires a login, gives the handler the caller's ports, and turns exceptions into messages.
  private void delegate(HTTPServerRequest, HTTPServerResponse) @safe page(string title, string active, PageHandler handler) {
    return (HTTPServerRequest req, HTTPServerResponse res) @safe {
      auto view = viewOf(title, active);
      if (!view.caller.isAuthenticated)
        return toLogin(req, res);
      try
        handler(req, res, ports.forCaller(view.caller), view);
      catch (Exception e) {
        if (res.headerWritten)
          throw e;
        view.error = messageOf(e);
        res.statusCode = statusOf(e);
        if (isFragmentRequest(req)) { // keep the page with the user's input, show the message only
          res.headers["HX-Retarget"] = "#messages";
          res.headers["HX-Reswap"] = "innerHTML";
          immutable oob = false;
          res.writeBody(fragment!("messages.dt", view, oob), "text/html; charset=utf-8");
        } else
          show(req, res, view, "");
      }
    };
  }

  private View viewOf(string title, string active) {
    View v;
    v.t = requestScope.translator;
    v.caller = currentCaller;
    v.title = title;
    v.active = active;
    v.mode = mode;
    v.storage = config.storage;
    v.odataPath = config.odataPath;
    return v;
  }

  private static void redirect(HTTPServerRequest req, HTTPServerResponse res, string path) {
    if (req.headers.get("HX-Request", "") == "true") {
      res.headers["HX-Redirect"] = path;
      res.writeBody("", "text/html");
    } else
      res.redirect(path, 303);
  }

  // ── Login and preferences ─────────────────────────────────────────────

  private void toLogin(HTTPServerRequest req, HTTPServerResponse res) {
    if (config.authMode == AuthMode.session)
      redirect(req, res, "/login");
    else {
      res.statusCode = 401;
      res.writeBody(requestScope.translator("Authentication is required"), "text/plain; charset=utf-8");
    }
  }

  private void showLogin(HTTPServerRequest req, HTTPServerResponse res) {
    if (currentCaller.isAuthenticated)
      return redirect(req, res, "/");
    auto view = viewOf("Sign in", "");
    auto tenant = config.defaultTenant;
    res.writeBody(fragment!("login.dt", view, tenant), "text/html; charset=utf-8");
  }

  private void login(HTTPServerRequest req, HTTPServerResponse res) {
    try {
      auto result = ports.authenticate.login(LoginRequest(req.form.get("tenant", "").strip,
          req.form.get("userName", "").strip, req.form.get("password", ""), requestScope.clientAddress, requestScope.userAgent));
      setSessionCookie(res, result.token, config);
      redirect(req, res, "/");
    } catch (AuditLogException e) {
      auto view = viewOf("Sign in", "");
      view.error = messageOf(e);
      res.statusCode = statusOf(e);
      immutable oob = false;
      res.writeBody(fragment!("messages.dt", view, oob), "text/html; charset=utf-8");
    }
  }

  private void logout(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    if (requestScope.token.length)
      p.authenticate.logout(requestScope.token);
    res.setCookie(sessionCookie, null);
    redirect(req, res, "/login");
  }

  /// The window opens this address once; the token then moves into a cookie.
  private void startDesktop(HTTPServerRequest req, HTTPServerResponse res) {
    if (req.query.get("token", "") != localToken)
      return toLogin(req, res);
    setSessionCookie(res, localToken, config);
    redirect(req, res, "/");
  }

  private void chooseLanguage(HTTPServerRequest req, HTTPServerResponse res) {
    auto wanted = req.form.get("language", "");
    if (!supportedLanguages.any!(l => l.code == wanted))
      wanted = config.defaultLanguage;
    auto cookie = new Cookie();
    cookie.value = wanted;
    cookie.path = "/";
    cookie.sameSite = Cookie.SameSite.lax;
    cookie.maxAge = 365.days;
    res.cookies[languageCookie] = cookie;
    if (currentCaller.isAuthenticated)
      ports.authenticate.changeLanguage(currentCaller, wanted);
    res.headers["HX-Refresh"] = "true";
    res.writeBody("", "text/html");
  }

  private void profile(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto content = fragment!("profile.dt", view);
    show(req, res, view, content);
  }

  private void changePassword(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.authenticate.changePassword(view.caller, req.form.get("oldPassword", ""), req.form.get("newPassword", ""));
    redirect(req, res, "/login"); // all sessions ended, this one too
  }

  // ── Audit data ────────────────────────────────────────────────────────

  private void overview(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    if (!view.may(Permission.logsRead)) {
      auto nothing = fragment!("empty.dt", view);
      return show(req, res, view, nothing);
    }
    auto stats = p.statistics.statistics(view.caller.tenantId);
    auto q = AuditLogQueryRequest(view.caller.tenantId);
    q.limit = 8;
    auto table = logTable(p.retrieveAuditLogs.queryAuditLogs(q));
    auto content = fragment!("overview.dt", view, stats, table);
    show(req, res, view, content);
  }

  private static size_t pageOf(HTTPServerRequest req) {
    try
      return min(req.query.get("page", "0").to!size_t, 1_000_000);
    catch (Exception)
      return 0;
  }

  private static Table logTable(AuditLogEntry[] entries) {
    Table t;
    t.collection = AuditCollections.auditLogs;
    t.path = "/logs";
    t.headers = ["Time (UTC)", "Severity", "Category", "Message", "User", "Outcome"];
    foreach (e; entries)
      t.rows ~= Row(e.id.idText, [Cell(shortTime(e.timestamp)), severityCell(e.severity), Cell(e.category.to!string, "", true),
          Cell(e.message), Cell(e.userName.length ? e.userName : e.userId.idText), outcomeCell(e.outcome)]);
    return t;
  }

  private void logs(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto q = AuditLogQueryRequest(view.caller.tenantId);
    auto category = req.query.get("category", "");
    if (category.length)
      q.categories = categoriesOf([category]);
    q.timeFrom = parseTime(req.query.get("from", ""), "from");
    q.timeTo = parseTime(req.query.get("to", ""), "to");
    if (q.timeTo > 0) // the whole last day
      q.timeTo += 24L * 3600 * 10_000_000 - 1;
    auto number = pageOf(req);
    q.offset = cast(int) (number * pageSize);
    q.limit = cast(int) pageSize + 1; // one more tells whether there is a next page
    auto entries = p.retrieveAuditLogs.queryAuditLogs(q);
    auto table = logTable(entries[0 .. min(entries.length, pageSize)]);
    table.hasNext = entries.length > pageSize;
    table.total = p.retrieveAuditLogs.countAuditLogs(view.caller.tenantId);
    table.page = number;
    table.filterable = true;
    table.category = category;
    table.from = req.query.get("from", "");
    table.to = req.query.get("to", "");
    showTable(req, res, view, table);
  }

  private static void showTable(HTTPServerRequest req, HTTPServerResponse res, View view, Table table) {
    auto categories = [EnumMembers!AuditCategory].map!(c => c.to!string).array;
    auto content = fragment!("records.dt", view, table, categories);
    show(req, res, view, content);
  }

  /// A page of records that arrive as one list.
  private void showRecords(T)(HTTPServerRequest req, HTTPServerResponse res, View view, T[] records, string collection,
      string[] headers, Cell[]delegate(T) @safe cells) {
    Table table;
    table.collection = collection;
    table.path = view.active;
    table.headers = headers;
    table.total = records.length;
    table.page = pageOf(req);
    auto start = min(table.page * pageSize, records.length);
    auto end = min(start + pageSize, records.length);
    table.hasNext = end < records.length;
    foreach (r; records[start .. end])
      table.rows ~= Row(r.id.idText, cells(r));
    showTable(req, res, view, table);
  }

  private void securityEvents(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    showRecords(req, res, view, p.browseRecords.listSecurityEvents(view.caller.tenantId), AuditCollections.securityEvents,
      ["Time (UTC)", "Event", "User", "IP address", "Outcome"], (SecurityEvent e) @safe => [Cell(shortTime(e.timestamp)),
        Cell(e.eventType), Cell(e.userName.length ? e.userName : e.userId.idText), Cell(e.ipAddress), outcomeCell(e.outcome)]);
  }

  private void dataAccess(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    showRecords(req, res, view, p.browseRecords.listDataAccessLogs(view.caller.tenantId), AuditCollections.dataAccessLogs,
      ["Time (UTC)", "Accessed by", "Data subject", "Object", "Purpose"], (DataAccessLog e) @safe => [
        Cell(shortTime(e.timestamp)), Cell(e.accessedBy.idText), Cell(e.dataSubject),
        Cell(e.dataObjectType ~ " " ~ e.dataObjectId), Cell(e.purpose)]);
  }

  private void configChanges(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    showRecords(req, res, view, p.browseRecords.listConfigChangeLogs(view.caller.tenantId), AuditCollections.configChangeLogs,
      ["Time (UTC)", "Changed by", "Type", "Object", "Reason"], (ConfigChangeLog e) @safe => [
        Cell(shortTime(e.timestamp)), Cell(e.changedBy.idText), Cell(e.configType), Cell(e.configObjectId), Cell(e.reason)]);
  }

  private void details(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto tenant = view.caller.tenantId;
    auto id = req.params["id"];
    Json record;
    void found(Api, E)(E entity) {
      if (entity.isNull)
        throw new RecordNotFoundException("Record not found");
      record = serializeToJson(toRecord!Api(entity));
    }

    switch (req.params["collection"]) {
    case AuditCollections.auditLogs:
      found!LogRecord(p.retrieveAuditLogs.getAuditLog(tenant, toId!AuditLogId(id)));
      break;
    case AuditCollections.securityEvents:
      found!SecurityRecord(p.browseRecords.getSecurityEvent(tenant, toId!SecurityEventId(id)));
      break;
    case AuditCollections.dataAccessLogs:
      found!AccessRecord(p.browseRecords.getDataAccessLog(tenant, toId!DataAccessLogId(id)));
      break;
    case AuditCollections.configChangeLogs:
      found!ChangeRecord(p.browseRecords.getConfigChangeLog(tenant, toId!ConfigChangeLogId(id)));
      break;
    default:
      throw new RecordNotFoundException("Record not found");
    }
    string[2][] fields;
    foreach (string key, Json value; record.byKeyValue) {
      auto text = value.type == Json.Type.string ? value.get!string : value.toString;
      if (text.length && text != "[]")
        fields ~= [key, text];
    }
    res.writeBody(fragment!("details.dt", view, fields), "text/html; charset=utf-8");
  }

  // ── Retention and settings ────────────────────────────────────────────

  private void retention(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto policies = p.manageRetention.listPolicies(view.caller.tenantId);
    auto categories = [EnumMembers!AuditCategory].map!(c => c.to!string).array;
    auto content = fragment!("retention.dt", view, policies, categories);
    show(req, res, view, content);
  }

  private void createPolicy(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    demand(p.manageRetention.createPolicy(CreateRetentionPolicyRequest(view.caller.tenantId, req.form.get("name", "").strip,
        req.form.get("description", "").strip, numberFrom(req, "retentionDays"),
        categoriesOf(req.form.getAll("categories")), req.form.get("isDefault", "") == "on")));
    view.notice = view.t("Saved");
    retention(req, res, p, view);
  }

  private void deletePolicy(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    demand(p.manageRetention.deletePolicy(view.caller.tenantId, toId!RetentionPolicyId(req.params["id"])));
    view.notice = view.t("Deleted");
    retention(req, res, p, view);
  }

  private void runRetention(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto r = demand(p.enforceRetention.enforce(view.caller.tenantId));
    view.notice = view.t("Removed %s expired records", fieldLong(r.data, "removed"));
    retention(req, res, p, view);
  }

  private void settings(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto current = p.manageAuditConfig.getAuditConfig(view.caller.tenantId);
    auto settings = current.isNull ? ConfigRecord.init : toRecord!ConfigRecord(current);
    auto severities = [EnumMembers!AuditSeverity].map!(s => s.to!string).array;
    auto content = fragment!("settings.dt", view, settings, severities);
    show(req, res, view, content);
  }

  private void saveSettings(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    bool on(string name) {
      return req.form.get(name, "") == "on";
    }

    ConfigRecord c;
    c.name = req.form.get("name", "").strip;
    c.status = on("enabled") ? "enabled" : "disabled";
    c.logDataAccess = on("logDataAccess");
    c.logDataModification = on("logDataModification");
    c.logSecurityEvents = on("logSecurityEvents");
    c.logConfigurationChanges = on("logConfigurationChanges");
    c.enableDataMasking = on("enableDataMasking");
    c.maskedFields = req.form.get("maskedFields", "").split(",").map!(s => s.strip).filter!(s => s.length > 0).array;
    c.minimumSeverity = req.form.get("minimumSeverity", "info");
    demand(saveAuditConfig(p, view.caller.tenantId, c));
    view.notice = view.t("Saved");
    settings(req, res, p, view);
  }

  private static int numberFrom(HTTPServerRequest req, string field) {
    try
      return req.form.get(field, "").strip.to!int;
    catch (Exception)
      throw new AuditValidationException("Invalid value for " ~ field ~ ": " ~ req.form.get(field, ""));
  }

  // ── Import, export, backup ────────────────────────────────────────────

  private void data(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    immutable collections = transferCollections;
    auto content = fragment!("data.dt", view, collections);
    show(req, res, view, content);
  }

  private void download(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view, string fileName,
      string mimeType, string content) {
    if (downloadDir.length) {
      import std.file : exists, write;
      import std.path : buildPath, extension, stripExtension;

      auto path = buildPath(downloadDir, fileName);
      for (int n = 1; path.exists; n++) // never overwrite an earlier backup
        path = buildPath(downloadDir, "%s-%s%s".format(fileName.stripExtension, n, fileName.extension));
      () @trusted { write(path, content); }();
      view.notice = view.t("Saved as %s", path);
      return data(req, res, p, view);
    }
    res.headers["Content-Disposition"] = `attachment; filename="` ~ fileName ~ `"`;
    res.headers["Cache-Control"] = "no-store";
    res.writeBody(content, mimeType);
  }

  private void exportData(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto f = p.transfer.exportData(view.caller, req.query.get("collection", ""), req.query.get("format", "json"),
      parseTime(req.query.get("from", ""), "from"), parseTime(req.query.get("to", ""), "to"));
    download(req, res, p, view, f.fileName, f.mimeType, f.content);
  }

  private void backup(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto b = p.backup.createBackup(view.caller);
    download(req, res, p, view, view.caller.tenantId.idText ~ "-backup.json", "application/json", b.toString);
  }

  private static string uploaded(HTTPServerRequest req) {
    import std.file : readText, remove;

    auto file = "file" in req.files;
    if (file is null)
      throw new AuditValidationException("Choose a file");
    auto path = file.tempPath.toNativeString;
    return () @trusted {
      scope (exit)
        remove(path);
      try
        return readText(path);
      catch (Exception)
        throw new AuditValidationException("The file is not UTF-8 text");
    }();
  }

  private void importData(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto r = p.transfer.importData(view.caller, req.form.get("collection", ""), req.form.get("format", ""),
      uploaded(req), req.form.get("dryRun", "") == "on");
    if (r.errors.length)
      view.error = view.t("Nothing was imported") ~ ". " ~ r.errors.join("; ");
    else
      view.notice = r.dryRun ? view.t("Check passed: %s new, %s already present", r.imported, r.skipped)
        : view.t("Imported %s records, %s already present", r.imported, r.skipped);
    data(req, res, p, view);
  }

  private void restore(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    Json backup;
    auto text = uploaded(req);
    try
      backup = parseJsonString(text);
    catch (Exception)
      throw new AuditValidationException("This is not an audit log backup");
    auto r = p.backup.restoreBackup(view.caller, backup, req.form.get("acceptOtherTenant", "") == "on");
    view.notice = view.t("Restored %s records", r.restored.byValue.sum);
    data(req, res, p, view);
  }

  // ── Users, roles, tenants ─────────────────────────────────────────────

  private void users(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto users = p.manageUsers.listUsers(view.caller);
    auto roles = p.manageUsers.listRoles(view.caller);
    auto permissions = view.caller.permissions.map!(x => cast(string) x).array;
    auto content = fragment!("users.dt", view, users, roles, permissions);
    show(req, res, view, content);
  }

  private void createUser(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    SaveUserRequest u;
    u.userName = req.form.get("userName", "");
    u.displayName = req.form.get("displayName", "");
    u.email = req.form.get("email", "");
    u.password = req.form.get("password", "");
    u.roles = req.form.getAll("roles").dup;
    p.manageUsers.createUser(view.caller, u);
    view.notice = view.t("Saved");
    users(req, res, p, view);
  }

  private void switchUser(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    foreach (u; p.manageUsers.listUsers(view.caller))
      if (u.id == req.params["id"]) {
        p.manageUsers.updateUser(view.caller, u.id, SaveUserRequest(u.userName, u.displayName, u.email, "", u.roles,
            u.language, req.form.get("active", "") == "true"));
        view.notice = view.t("Saved");
        return users(req, res, p, view);
      }
    throw new RecordNotFoundException("User not found");
  }

  private void deleteUser(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.manageUsers.deleteUser(view.caller, req.params["id"]);
    view.notice = view.t("Deleted");
    users(req, res, p, view);
  }

  private void createRole(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.manageUsers.createRole(view.caller, RoleInfo(req.form.get("name", ""), req.form.get("description", "").strip,
        req.form.getAll("permissions").dup));
    view.notice = view.t("Saved");
    users(req, res, p, view);
  }

  private void deleteRole(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.manageUsers.deleteRole(view.caller, req.params["name"]);
    view.notice = view.t("Deleted");
    users(req, res, p, view);
  }

  private void tenants(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    auto tenants = p.manageTenants.listTenants(view.caller);
    auto content = fragment!("tenants.dt", view, tenants);
    show(req, res, view, content);
  }

  private void createTenant(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.manageTenants.createTenant(view.caller, CreateTenantRequest(req.form.get("id", ""), req.form.get("name", ""),
        req.form.get("adminUser", ""), req.form.get("adminPassword", "")));
    view.notice = view.t("Saved");
    tenants(req, res, p, view);
  }

  private void switchTenant(HTTPServerRequest req, HTTPServerResponse res, AuditLogPorts p, View view) {
    p.manageTenants.setTenantActive(view.caller, req.params["id"], req.form.get("active", "") == "true");
    view.notice = view.t("Saved");
    tenants(req, res, p, view);
  }
}
