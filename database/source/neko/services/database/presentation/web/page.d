/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The frame of every page: navigation, language, the signed-in user and the context for the right sidebar.
module neko.services.database.presentation.web.page;

import neko.services.database.domain;
import neko.services.database.domain.services.about;
import neko.services.database.domain.services.sql_text : isIdentifier;
import neko.services.database.ports;
import neko.services.database.presentation.http.gate : currentPrincipal;
import neko.services.database.presentation.http.language : currentLanguage, languageCookie;
import neko.services.database.presentation.i18n : Language, isLanguage, languages, message, translate;
import std.algorithm : any, startsWith;
import std.array : replace;
import std.conv : to;
import std.string : toUpper;
import vibe.http.common : Cookie, HTTPStatusException;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import vibe.http.status : HTTPStatus;
import vibe.textfilter.urlencode : urlEncode;

@safe:

struct NavItem {
    string key, href, icon, label;
    bool literal; /// a table name, not a text to translate
}

struct NavGroup {
    string label;
    NavItem[] items;
}

/// What the layout needs on every page.
struct AdminPage {
    string title, active, help;
    string lang = "en";
    NavGroup[] nav;
    string[] tables;
    bool locked; /// an open transaction locks the database
    string replicaOf; /// source, if the tenant is a read-only replica (only for administrators)
    string userName, roleLabel, tenant;
    string mode, storage, path;
    bool local; /// desktop: no login, one user
    bool canCreate, canMaintain, canManageAccess, canManageBackups, canManageReplication, canViewTenants;
    bool canMonitor, canManageViews, canManageWorkloads, canManageBindings, canManageProducts, canManageInstances, canTransact,
        canManageLogs;
    bool isSystem; /// system administrator: tenants, system users and the own account only
    string ok, err;

    enum product = productName;
    enum version_ = productVersion;
    enum architecture = productArchitecture;

    /// A text in the language of the page.
    string t(Args...)(string text, Args values) const {
        return translate(lang, text, values);
    }

    /// A message of the core in the language of the page.
    string msg(string text) const {
        return message(lang, text);
    }

    const(Language)[] allLanguages() const {
        return languages;
    }

    string initial() const {
        import std.array : front;
        import std.utf : byDchar;

        return userName.length ? userName.byDchar.front.to!string.toUpper : "?";
    }
}

/// Builds the frame and answers errors. Shared by all pages.
final class PageFrame {
    ISqlUseCase sql;
    IReplicationUseCase replication;
    IHealthUseCase health;
    string modeName = "multi";
    bool local, fiori;

    AdminPage page(HTTPServerRequest req, string title, string active, string help = "") {
        AdminPage p;
        p.lang = currentLanguage;
        p.title = p.t(title);
        p.active = active;
        p.help = help;
        p.ok = p.msg(req.query.get("ok", ""));
        p.err = p.msg(req.query.get("err", ""));
        p.mode = modeName;
        p.storage = health is null ? "" : health.live().storage;
        p.local = local;
        p.path = req.requestPath.toString;
        auto me = currentPrincipal();
        p.userName = me.name;
        p.roleLabel = me.role.length ? me.role : p.t("table access only");
        p.tenant = me.tenant;
        p.isSystem = me.isSystem;
        p.canCreate = me.can(Permission.create);
        p.canMaintain = me.can(Permission.maintain);
        p.canManageAccess = me.can(Permission.manageAccess) && !local;
        p.canManageBackups = me.can(Permission.manageBackups);
        p.canManageReplication = me.can(Permission.manageReplication) && !local;
        p.canViewTenants = me.can(Permission.viewTenants);
        p.canMonitor = me.can(Permission.monitor);
        p.canManageViews = me.can(Permission.manageViews);
        p.canManageWorkloads = me.can(Permission.manageWorkloads);
        p.canManageBindings = me.can(Permission.manageBindings) && !local;
        p.canManageProducts = me.can(Permission.manageDataProducts);
        p.canManageInstances = me.can(Permission.manageInstances);
        p.canTransact = me.can(Permission.transact);
        p.canManageLogs = me.can(Permission.manageLogs);
        immutable canViewLogs = me.can(Permission.viewLogs);

        if (p.isSystem) {
            NavItem[] items;
            if (p.canViewTenants)
                items ~= NavItem("tenants", "/admin/tenants", "building", "Tenants");
            if (me.can(Permission.viewInstances))
                items ~= NavItem("instances", "/admin/instances", "server-2", "Database instances");
            if (p.canManageAccess)
                items ~= [NavItem("users", "/admin/users", "user-shield", "System administrators"),
                    NavItem("roles", "/admin/roles", "shield-check", "Roles")];
            if (canViewLogs)
                items ~= NavItem("logs", "/admin/logs", "list-details", "Logs");
            items ~= NavItem("help", "/admin/help", "help-circle", "Help");
            p.nav = [NavGroup("", items)];
            return p;
        }

        try
            p.tables = sql.listTables();
        catch (Exception)
            p.locked = true;
        if (p.canManageReplication)
            try {
                auto status = replication.replicationStatus();
                if (status.replica)
                    p.replicaOf = status.url;
            } catch (Exception) {
            }

        auto data = [NavItem("dashboard", "/admin", "layout-dashboard", "Dashboard"), NavItem("sql", "/admin/sql", "terminal-2", "SQL Console"),
            NavItem("stats", "/admin/stats", "chart-bar", "Statistics"),
            NavItem("data", "/admin/data", "transfer", "Import and export"),
            NavItem("assistant", "/admin/assistant", "message-chatbot", "Assistant")];
        p.nav ~= NavGroup("", data);
        NavItem[] cloud;
        if (p.canMonitor)
            cloud ~= [NavItem("monitoring", "/admin/monitoring", "activity", "Monitoring"),
                NavItem("advisors", "/admin/advisors", "bulb", "Advisors")];
        if (p.canManageWorkloads)
            cloud ~= NavItem("workloads", "/admin/workloads", "adjustments", "Workload management");
        cloud ~= [NavItem("views", "/admin/views", "cube", "Calculation views"),
            NavItem("dataproducts", "/admin/dataproducts", "packages", "Data products")];
        if (p.canManageBindings)
            cloud ~= NavItem("bindings", "/admin/bindings", "plug", "Service bindings");
        p.nav ~= NavGroup("Cloud", cloud);
        NavItem[] admin;
        if (p.canManageAccess)
            admin ~= [NavItem("users", "/admin/users", "users", "Users"), NavItem("roles", "/admin/roles", "shield-check", "Roles"),
                NavItem("network", "/admin/network", "network", "Allowed networks")];
        if (p.canManageBackups)
            admin ~= NavItem("backups", "/admin/backups", "archive", "Backups");
        if (p.canManageReplication)
            admin ~= NavItem("replication", "/admin/replication", "refresh", "Replication");
        if (canViewLogs)
            admin ~= NavItem("logs", "/admin/logs", "list-details", "Logs");
        if (admin.length)
            p.nav ~= NavGroup("Administration", admin);
        NavItem[] tables;
        foreach (t; p.tables)
            tables ~= NavItem("table:" ~ t, "/admin/tables/" ~ t, "table", t, true);
        if (tables.length)
            p.nav ~= NavGroup("Tables", tables);
        NavItem[] more = [NavItem("help", "/admin/help", "help-circle", "Help")];
        if (fiori)
            more ~= NavItem("fiori", "/ui5/", "apps", "Fiori client");
        p.nav ~= NavGroup("More", more);
        return p;
    }

    void error(HTTPServerRequest req, HTTPServerResponse res, HTTPStatus status, string text) {
        auto page = this.page(req, "Error", "");
        page.err = page.msg(text);
        res.statusCode = status;
        res.render!("error.dt", page);
    }

    /// Answers with the page, or with the error and its status.
    void show(HTTPServerRequest req, HTTPServerResponse res, scope void delegate() @safe work) {
        try
            work();
        catch (AccessDenied e)
            error(req, res, HTTPStatus.forbidden, e.msg);
        catch (NotFound e)
            error(req, res, HTTPStatus.notFound, e.msg);
        catch (HTTPStatusException e)
            throw e;
        catch (Exception e)
            error(req, res, HTTPStatus.badRequest, e.msg);
    }

    /// Makes a change and goes back with the result as a notice (Post/Redirect/Get). `target` is evaluated after `work`, so
    /// it may depend on the result.
    void act(HTTPServerRequest req, HTTPServerResponse res, lazy string target, string delegate() @safe work) {
        string query = req.form.get("back", "");
        if (query.any!(c => c == '\r' || c == '\n' || c == '#'))
            query = "";
        if (query.length)
            query ~= "&";
        try
            query ~= "ok=" ~ urlEncode(work());
        catch (HTTPStatusException e)
            throw e;
        catch (Exception e)
            query ~= "err=" ~ urlEncode(e.msg);
        res.redirect(target ~ "?" ~ query);
    }

    /// The choice of the user menu. Also on the login page, so it needs no login.
    void setLanguage(HTTPServerRequest req, HTTPServerResponse res) {
        auto language = req.form.get("language", "");
        if (isLanguage(language)) {
            auto cookie = res.setCookie(languageCookie, language, "/", Cookie.Encoding.none);
            cookie.sameSite = Cookie.SameSite.lax;
            cookie.httpOnly = true;
            cookie.maxAge = 365 * 24 * 3600;
        }
        auto back = req.form.get("path", "");
        res.redirect(isConsolePath(back) ? back : "/admin");
    }
}

/// Only back into the console, never to another server.
bool isConsolePath(string path) {
    return (path == "/admin" || path.startsWith("/admin/")) && !path.any!(c => c < ' ' || c == '\\');
}

unittest {
    assert(isConsolePath("/admin/sql") && !isConsolePath("//evil.example") && !isConsolePath("/administrator")
            && !isConsolePath("/admin/\r\nX: 1") && !isConsolePath("https://evil.example/admin/"));
}
