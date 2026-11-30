/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Steuerung des Admin-Clients: Anmeldung, Navigation und alle Aktionen. Jede Anfrage der Oberfläche (aus dem
/// Webview-Fenster) wird hier zu Aufrufen des REST-Clients und zu einer Seite, einem htmx-Fragment oder einer
/// Weiterleitung. Der Client hat genau eine Sitzung, wie das frühere GTK-Fenster.
///
/// Schutz der lokalen Oberfläche: Sie lauscht nur auf 127.0.0.1. Das Fenster öffnet sie einmal mit einem
/// Zufallsschlüssel (/start?key=…), der als Cookie (HttpOnly, SameSite=Strict) gesetzt wird; ohne ihn antwortet jede
/// Seite mit 403. Andere Programme oder Webseiten im Browser kennen den Schlüssel nicht, und der Host-Kopf muss
/// 127.0.0.1 oder localhost sein (gegen DNS-Rebinding).
module neko.services.database.presentation.gui.controllers.app;

import neko.services.database.presentation.gui.controllers.http;
import neko.services.database.presentation.gui.models.api;
import neko.services.database.presentation.gui.views.cloud;
import neko.services.database.presentation.gui.views.html;
import neko.services.database.presentation.gui.views.pages;
import std.algorithm : canFind, map, startsWith;
import std.array : array, split;
import std.conv : to;
import std.format : format;
import std.json : JSONValue;
import std.string : strip, toUpper;

/// Name des Cookies mit dem Schlüssel des Fensters.
enum keyCookie = "hdbkey";

final class AdminApp {
    private enum pageSize = 100;
    private enum logPageSize = 200;

    private IHttpTransport transport;
    private string key;
    private ushort port; // 0: Host nicht prüfen (Tests)
    private HdbClient client;
    private string serverUrl, tenant, user;
    private string flashOk, flashErr, loginMessage;
    private string sqlTransaction, sqlDraft = "SELECT * FROM ";
    private string[2][] transcript;
    private LogInfo[] logInfos;

    this(IHttpTransport transport, string serverUrl, string key) {
        this.transport = transport;
        this.serverUrl = serverUrl;
        this.key = key;
    }

    /// Port, auf dem der Server lauscht (für die Prüfung des Host-Kopfs).
    void listenOn(ushort port) {
        this.port = port;
    }

    /// Adresse, die das Fenster als erstes öffnet.
    string startUrl() const {
        return format("http://127.0.0.1:%s/start?key=%s", port, key);
    }

    bool signedIn() const {
        return client !is null && client.signedIn;
    }

    Response handle(ref Request req) {
        if (port != 0) {
            auto host = req.header("host");
            if (host != format("127.0.0.1:%s", port) && host != format("localhost:%s", port))
                return Response.text("Unknown host", 403);
        }
        auto s = req.segments;
        if (s.length == 2 && s[0] == "assets" && req.method == "GET") {
            auto a = asset(s[1]);
            if (a[0].length == 0)
                return Response.text("Not found", 404);
            auto r = Response.text(a[1], 200, a[0]);
            return r;
        }
        if (s.length == 1 && s[0] == "start") {
            if (!sameSecret(req["key"], key))
                return Response.text("Invalid key. Open hdb-admin from its window.", 403);
            auto r = Response.redirect("/");
            r.headers["Set-Cookie"] = keyCookie ~ "=" ~ key ~ "; Path=/; HttpOnly; SameSite=Strict";
            return r;
        }
        if (!sameSecret(req.cookie(keyCookie), key))
            return Response.text("Open hdb-admin from its window.", 403);
        if (req.method != "GET" && req.method != "POST")
            return Response.text("Method not allowed", 405);
        if (req.method == "POST" && req.header("origin").length && req.header("origin") != "null"
                && !req.header("origin").startsWith("http://127.0.0.1:") && !req.header("origin").startsWith("http://localhost:"))
            return Response.text("Cross-origin request refused", 403);

        if (s.length && s[0] == "login")
            return loginRoutes(req, s);
        if (!signedIn)
            return toLogin(req);
        try
            return route(req, s);
        catch (ApiError e) {
            if (e.status == 401 || !client.signedIn)
                return sessionEnded(req);
            throw e;
        }
    }

    // --- Anmeldung ---

    private Response loginRoutes(ref Request req, string[] s) {
        if (s.length == 2 && s[1] == "tenant")
            return Response.html(tenantField(probe(req["server"]), tenant));
        if (req.method == "GET") {
            auto message = loginMessage;
            loginMessage = null;
            return Response.html(loginView(serverUrl, tenant, user, probe(serverUrl), message, ""));
        }
        serverUrl = req["server"].strip;
        tenant = req["tenant"].strip;
        user = req["user"].strip;
        try {
            auto next = new HdbClient(transport, serverUrl);
            next.login(tenant, user, req["password"]);
            client = next;
            serverUrl = client.serverUrl;
            tenant = client.me.tenant;
            user = client.me.name;
        } catch (Exception e)
            return Response.html(loginView(serverUrl, tenant, user, probe(serverUrl), "", e.msg));
        sqlTransaction = null;
        transcript = null;
        flashOk = flashErr = null;
        loadLogs();
        return Response.redirect("/");
    }

    /// Betriebsart des Servers; ist er nicht erreichbar, bleibt das Mandantenfeld da (der Fehler kommt beim Anmelden).
    private ServerInfo probe(string url) {
        try
            return new HdbClient(transport, url).info();
        catch (Exception)
            return ServerInfo.init;
    }

    private void loadLogs() {
        logInfos = null;
        if (!client.me.can("viewLogs"))
            return;
        // Ältere Server kennen die Protokolle nicht (404): dann fehlen nur diese Seiten
        try
            logInfos = client.logs();
        catch (ApiError e) {
            if (e.status == 401)
                throw e;
            if (e.status != 404)
                flashErr = "The logs can't be loaded: " ~ e.msg;
        }
    }

    private Response toLogin(ref Request req) {
        // Ein Fragment (Dialog, Ergebnis) darf nicht die Anmeldeseite in sich aufnehmen: htmx lädt dann die ganze Seite
        if (req.htmx && req.header("hx-boosted") != "true") {
            auto r = Response.html("");
            r.headers["HX-Redirect"] = "/login";
            return r;
        }
        return Response.redirect("/login");
    }

    /// Der Server hat die Sitzung beendet (abgelaufen, Passwort geändert, Netz nicht erlaubt): neu anmelden.
    private Response sessionEnded(ref Request req) {
        client = null;
        loginMessage = "Your session has ended. Please sign in again.";
        return toLogin(req);
    }

    // --- Navigation ---

    private NavItem[] navigation() {
        auto me = client.me;
        NavItem[] nav;
        if (me.isSystem) {
            nav ~= NavItem("", "System");
            if (me.can("viewInstances"))
                nav ~= NavItem("/instances", "Instances", "server");
            if (me.can("viewTenants"))
                nav ~= NavItem("/tenants", "Tenants", "building");
        } else {
            nav ~= NavItem("", "Data");
            nav ~= NavItem("/tables", "Tables", "table");
            nav ~= NavItem("/sql", "SQL console", "terminal-2");
            nav ~= NavItem("/stats", "Statistics", "chart-bar");
            if (me.can("manageBackups"))
                nav ~= NavItem("/backups", "Backups", "archive");
            if (me.can("monitor") || me.can("manageWorkloads")) {
                nav ~= NavItem("", "Operations");
                if (me.can("monitor")) {
                    nav ~= NavItem("/monitoring", "Monitoring", "activity");
                    nav ~= NavItem("/advisors", "Advisors", "bulb");
                }
                nav ~= NavItem("/workloads", "Workloads", "adjustments");
            }
            nav ~= NavItem("", "Modeling");
            nav ~= NavItem("/views", "Calculation views", "chart-pie");
            if (me.can("manageBindings"))
                nav ~= NavItem("/bindings", "Bindings", "plug");
            nav ~= NavItem("/products", "Data products", "package");
        }
        if (me.can("manageAccess") || logInfos.length) {
            nav ~= NavItem("", "Administration");
            if (me.can("manageAccess"))
                nav ~= NavItem("/users", "Users", "users");
            foreach (info; logInfos)
                nav ~= NavItem("/logs/" ~ seg(info.kind), info.title, info.kind == "audit" ? "shield-check" : "file-text");
        }
        nav ~= NavItem("", "Help");
        nav ~= NavItem("/assistant", "Assistant", "message-chatbot");
        return nav;
    }

    /// Ganze Seite; Meldungen gelten einmal.
    private Response page(PageView view, string active, string error = "") {
        Shell shell;
        shell.nav = navigation();
        shell.active = active;
        shell.user = client.me.name;
        shell.tenant = client.me.tenant;
        shell.role = client.me.role;
        shell.server = client.serverUrl;
        shell.ok = flashOk;
        shell.err = error.length ? error : flashErr;
        flashOk = flashErr = null;
        return Response.html(layout(shell, view));
    }

    /// Seite, deren Daten nicht geladen werden konnten: Rahmen mit Fehlermeldung.
    private Response failedPage(string title, string active, ApiError e) {
        if (e.status == 401 || !client.signedIn)
            throw e;
        return page(PageView(title, "", "", ""), active, e.msg);
    }

    private Response show(string title, string active, PageView delegate() build) {
        try
            return page(build(), active);
        catch (ApiError e)
            return failedPage(title, active, e);
    }

    /// Dialog (htmx-Fragment); misslingt das Laden, zeigt ein Dialog den Fehler.
    private Response dialog(string delegate() build) {
        try
            return Response.html(build());
        catch (ApiError e) {
            if (e.status == 401 || !client.signedIn)
                throw e;
            return Response.html(infoDialog("Error", alert("danger", e.msg), ""));
        }
    }

    /// Aktion mit POST; danach zurück zu `back`, mit Erfolgs- oder Fehlermeldung.
    private Response act(string back, string delegate() action) {
        try
            flashOk = action();
        catch (ApiError e) {
            if (e.status == 401 || !client.signedIn)
                throw e;
            flashErr = e.msg;
        }
        return Response.redirect(back);
    }

    // --- Routen ---

    private Response route(ref Request req, string[] s) {
        immutable get = req.method == "GET";
        auto me = client.me;
        if (s.length == 0) {
            foreach (item; navigation())
                if (item.href.length)
                    return Response.redirect(item.href);
        }
        auto r = req; // für die Delegates
        switch (s[0]) {
        case "logout":
            if (get)
                break;
            client.logout();
            client = null;
            return Response.redirect("/login");
        case "password":
            if (get)
                return Response.html(passwordDialog());
            try {
                matching(r["replacement"], r["confirm"]);
                client.changePassword(r["current"], r["replacement"]);
            } catch (ApiError e) {
                if (e.status == 401)
                    throw e;
                flashErr = e.msg;
                return Response.redirect("/");
            }
            client = null;
            loginMessage = "Password changed. Sign in with the new password.";
            return Response.redirect("/login");

        case "tables":
            if (!get)
                break;
            auto table = s.length > 1 ? s[1] : "";
            return show("Tables", "/tables", {
                auto names = client.tables();
                Grid rows;
                string error;
                long offset;
                if (table.length) {
                    try {
                        offset = r["offset"].length ? r["offset"].to!long : 0;
                        rows = client.rows(table, r["where"], pageSize, offset);
                    } catch (ApiError e) {
                        if (e.status == 401)
                            throw e;
                        flashErr = e.msg;
                    } catch (Exception e)
                        flashErr = "Invalid offset";
                }
                return tablesView(names, table, r["where"], rows, offset, pageSize);
            });
        case "sql":
            if (get)
                return page(consoleView(sqlDraft, sqlTransaction.length > 0), "/sql");
            return Response.html(runSql(r["statement"]));
        case "stats":
            return show("Statistics", "/stats", () => statsView(client.stats()));

        case "users":
            return usersRoutes(r, s);
        case "backups":
            return backupsRoutes(r, s);
        case "tenants":
            return tenantsRoutes(r, s);
        case "logs":
            return logsRoutes(r, s);
        case "instances":
            return instancesRoutes(r, s);
        case "monitoring":
            return monitoringRoutes(r, s);
        case "advisors":
            if (get)
                return show("Advisors", "/advisors", () => advisorsView(client.request("GET", "/api/v1/advisors")));
            if (s.length == 2 && s[1] == "run")
                return act("/advisors", {
                    client.request("POST", "/api/v1/advisors/run", JSONValue(cast(JSONValue[string]) null));
                    return "Advisors ran.";
                });
            break;
        case "workloads":
            return workloadsRoutes(r, s);
        case "views":
            return viewsRoutes(r, s);
        case "bindings":
            return bindingsRoutes(r, s);
        case "products":
            if (get)
                return show("Data products", "/products", () => productsView(client.request("GET", "/api/v1/dataproducts"),
                        me.can("manageDataProducts")));
            if (s.length == 3 && (s[2] == "install" || s[2] == "uninstall")) {
                auto id = s[1];
                return act("/products", {
                    client.request(s[2] == "install" ? "POST" : "DELETE", "/api/v1/dataproducts/" ~ seg(id) ~ "/install");
                    return s[2] == "install" ? id ~ " installed." : id ~ " uninstalled.";
                });
            }
            break;
        case "assistant":
            if (get)
                return page(assistantView(transcript), "/assistant");
            if (s.length == 2 && s[1] == "clear") {
                transcript = null;
                return Response.redirect("/assistant");
            }
            return Response.html(ask(r["message"]));
        default:
            break;
        }
        return Response.text("Not found", 404);
    }

    /// Führt die Anweisungen nacheinander aus und stoppt beim ersten Fehler (wie die Konsole im Browser). Die mit
    /// BEGIN begonnene Transaktion gilt auch für spätere Ausführungen, bis COMMIT oder ROLLBACK.
    private string runSql(string text) {
        sqlDraft = text.strip;
        ConsoleItem[] items;
        foreach (statement; splitStatements(text)) {
            ConsoleItem item;
            item.statement = statement;
            immutable verb = statement.toUpper;
            try {
                item.result = client.sql(statement, sqlTransaction);
                if (item.result.transaction.length)
                    sqlTransaction = item.result.transaction;
            } catch (ApiError e) {
                if (e.status == 401 || !client.signedIn)
                    throw e;
                item.error = e.msg;
            }
            if (verb.startsWith("COMMIT") || verb.startsWith("ROLLBACK"))
                sqlTransaction = null; // auch im Fehlerfall: die Transaktion ist dann abgelaufen oder beendet
            items ~= item;
            if (item.error.length)
                break;
        }
        return consoleResults(items, sqlTransaction.length > 0);
    }

    private string ask(string message) {
        message = message.strip;
        if (message.length == 0)
            return "";
        try {
            auto reply = client.request("POST", "/api/v1/assistant", JSONValue(["message": JSONValue(message)]));
            transcript ~= [message, reply["text"].str];
            return assistantReply(message, reply["text"].str);
        } catch (ApiError e) {
            if (e.status == 401 || !client.signedIn)
                throw e;
            return alert("danger", e.msg);
        }
    }

    private Response usersRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        immutable system = client.me.isSystem;
        if (s.length == 1)
            return get ? show("Users", "/users", () => usersView(client.users()))
                : act("/users", {
                    matching(r["password"], r["confirm"]);
                    client.createUser(r["name"].strip, r["password"], r["role"]);
                    return "User " ~ r["name"].strip ~ " created.";
                });
        if (s.length == 2 && s[1] == "new" && get)
            return dialog(() => newUserDialog(client.roles(), system));
        auto name = s[1];
        auto action = s.length > 2 ? s[2] : "";
        if (get && action == "edit")
            return dialog({
                foreach (u; client.users())
                    if (u.name == name)
                        return editUserDialog(name, u.role, u.active, client.roles(), system);
                throw new ApiError(404, "User " ~ name ~ " not found");
            });
        if (get && action == "password")
            return dialog(() => resetPasswordDialog(name));
        if (get)
            return Response.text("Not found", 404);
        switch (action) {
        case "":
        case "toggle":
            return act("/users", {
                client.updateUser(name, r["role"], r.checked("active") && r["active"].length);
                return "User " ~ name ~ " saved.";
            });
        case "password":
            return act("/users", {
                matching(r["password"], r["confirm"]);
                client.resetPassword(name, r["password"]);
                return "Password reset for " ~ name ~ ".";
            });
        case "delete":
            return act("/users", { client.deleteUser(name); return "User " ~ name ~ " deleted."; });
        default:
            return Response.text("Not found", 404);
        }
    }

    private Response backupsRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        if (s.length == 1)
            return get ? show("Backups", "/backups", () => backupsView(client.backups()))
                : act("/backups", () => "Backup " ~ client.createBackup(r["label"].strip).name ~ " created.");
        if (get && s[1] == "new")
            return dialog(() => createBackupDialog());
        if (s[1] == "retention" && s.length == 2) {
            if (get)
                return dialog({
                    long days = 15;
                    try
                        days = client.request("GET", "/api/v1/backups/schedule")["retentionDays"].integer;
                    catch (ApiError e)
                        if (e.status == 401)
                            throw e;
                    return retentionDialog(days);
                });
            return act("/backups", {
                auto reply = client.request("PUT", "/api/v1/backups/retention",
                    JSONValue(["retentionDays": JSONValue(number(r["days"]))]));
                return format("Automatic backups are now kept for %s days.", reply["retentionDays"].integer);
            });
        }
        if (get || s.length != 3)
            return Response.text("Not found", 404);
        auto name = s[1];
        if (s[2] == "restore")
            return act("/backups", () => "Database restored. The previous state is saved as "
                    ~ client.restoreBackup(name) ~ ".");
        if (s[2] == "delete")
            return act("/backups", { client.deleteBackup(name); return "Backup " ~ name ~ " deleted."; });
        return Response.text("Not found", 404);
    }

    private Response tenantsRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        if (s.length == 1)
            return get ? show("Tenants", "/tenants", () => tenantsView(client.tenants(), client.me.can("manageTenants")))
                : act("/tenants", {
                    matching(r["password"], r["confirm"]);
                    client.createTenant(r["name"].strip, r["label"].strip, r["admin"].strip, r["password"]);
                    return "Tenant " ~ r["name"].strip ~ " created.";
                });
        if (get && s[1] == "new")
            return dialog(() => newTenantDialog());
        auto name = s[1];
        auto action = s.length > 2 ? s[2] : "";
        if (get && action == "edit")
            return dialog({
                foreach (t; client.tenants())
                    if (t.name == name)
                        return editTenantDialog(t);
                throw new ApiError(404, "Tenant " ~ name ~ " not found");
            });
        if (get)
            return Response.text("Not found", 404);
        if (action == "")
            return act("/tenants", {
                client.updateTenant(name, r["label"].strip, r.checked("active"));
                return "Tenant " ~ name ~ " saved.";
            });
        if (action == "delete")
            return act("/tenants", { client.deleteTenant(name); return "Tenant " ~ name ~ " deleted."; });
        return Response.text("Not found", 404);
    }

    private Response logsRoutes(Request r, string[] s) {
        if (s.length < 2)
            return Response.text("Not found", 404);
        LogInfo info;
        bool found;
        foreach (i; logInfos)
            if (i.kind == s[1]) {
                info = i;
                found = true;
            }
        if (!found)
            return Response.text("Not found", 404);
        auto base = "/logs/" ~ seg(info.kind);
        immutable withTenant = client.me.isSystem && info.kind != "application";
        immutable get = r.method == "GET";
        if (s.length == 2 && get)
            return show(info.title, base, {
                LogFilter f;
                f.limit = logPageSize;
                f.severity = r["severity"];
                f.category = r["category"];
                f.text = r["text"];
                f.actor = r["actor"];
                f.tenant = withTenant ? r["tenant"] : "";
                long[] previous;
                try {
                    f.before = r["before"].length ? r["before"].to!long : 0;
                    foreach (p; r["prev"].split(","))
                        if (p.length)
                            previous ~= p.to!long;
                } catch (Exception)
                    throw new ApiError(400, "Invalid page");
                return logView(info, f, client.logEntries(info.kind, f), previous, withTenant, logPageSize);
            });
        if (s.length == 4 && s[2] == "entry" && get)
            return dialog({
                LogFilter f;
                f.limit = 1;
                f.before = number(s[3]) + 1;
                auto rows = client.logEntries(info.kind, f).rows;
                if (rows.length == 0 || rows[0].id.to!string != s[3])
                    throw new ApiError(404, "The entry no longer exists.");
                return logEntryDialog(info, rows[0]);
            });
        if (s.length == 3 && s[2] == "settings") {
            if (get)
                return dialog(() => logSettingsDialog(info));
            return act(base, {
                LogSettingsData next;
                next.enabled = r.checked("enabled");
                next.minSeverity = r["minSeverity"];
                next.retentionDays = cast(int) number(r["retentionDays"]);
                next.maxEntries = number(r["maxEntries"]);
                foreach (c; r.all("categories"))
                    if (!next.categories.canFind(c))
                        next.categories ~= c;
                auto saved = client.updateLogSettings(info.kind, next);
                foreach (ref i; logInfos)
                    if (i.kind == info.kind)
                        i.settings = saved;
                return info.title ~ " settings saved.";
            });
        }
        return Response.text("Not found", 404);
    }

    private Response instancesRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        auto me = client.me;
        enum api = "/api/v1/cloud/instances";
        if (s.length == 1)
            return get ? show("Instances", "/instances", () => instancesView(client.request("GET", api),
                    me.can("manageInstances"), me.can("monitor")))
                : act("/instances", {
                    JSONValue b = [
                        "name": JSONValue(r["name"].strip), "description": JSONValue(r["description"]),
                        "memoryGb": JSONValue(number(r["memory"], 32)), "performanceClass": JSONValue(r["class"]),
                        "nseEnabled": JSONValue(r.checked("nse")), "ecnNodes": JSONValue(number(r["ecn"])),
                        "adminName": JSONValue(r["admin"].strip), "adminPassword": JSONValue(r["password"])
                    ];
                    if (r["storage"].strip.length)
                        b["storageGb"] = number(r["storage"]);
                    client.request("POST", api, b);
                    return "Instance " ~ r["name"].strip ~ " created.";
                });
        if (get && s[1] == "new")
            return dialog(() => newInstanceDialog());
        auto name = s[1];
        auto path = api ~ "/" ~ seg(name);
        auto action = s.length > 2 ? s[2] : "";
        if (get && action == "resize")
            return dialog(() => resizeDialog(client.request("GET", path)));
        if (get && action == "advisors")
            return dialog(() => recommendationsDialog("Advisors for " ~ name, client.request("GET", path ~ "/advisors")));
        if (get)
            return Response.text("Not found", 404);
        switch (action) {
        case "resize":
            return act("/instances", {
                client.request("PATCH", path, JSONValue([
                        "memoryGb": JSONValue(number(r["memory"])), "storageGb": JSONValue(number(r["storage"])),
                        "performanceClass": JSONValue(r["class"]), "nseEnabled": JSONValue(r.checked("nse")),
                        "ecnNodes": JSONValue(number(r["ecn"]))
                    ]));
                return "Instance " ~ name ~ " resized.";
            });
        case "start":
        case "stop":
            return act("/instances", {
                client.request("POST", path ~ "/" ~ action);
                return "Instance " ~ name ~ (action == "start" ? " started." : " stopped.");
            });
        case "delete":
            return act("/instances", { client.request("DELETE", path); return "Instance " ~ name ~ " deleted."; });
        default:
            return Response.text("Not found", 404);
        }
    }

    private Response monitoringRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        if (s.length == 1 && get)
            return show("Monitoring", "/monitoring", () => monitoringView(client.request("GET", "/api/v1/monitoring"),
                    client.request("GET", "/api/v1/monitoring/traces?limit=500"), client.me.can("manageWorkloads")));
        if (s.length != 2)
            return Response.text("Not found", 404);
        if (s[1] == "issues" && get)
            return dialog(() => infoDialog("Issue summary", pre(client.request("GET", "/api/v1/monitoring/issues")["text"].str)));
        if (s[1] == "trace") {
            if (get)
                return dialog(() => traceSettingsDialog(client.request("GET", "/api/v1/monitoring/trace-settings")));
            return act("/monitoring", {
                client.request("PUT", "/api/v1/monitoring/trace-settings", JSONValue([
                        "sqlTrace": JSONValue(r.checked("sql")), "traceErrors": JSONValue(r.checked("errors")),
                        "expensiveThresholdMs": JSONValue(number(r["expensive"])),
                        "maxEntries": JSONValue(number(r["max"], 2000))
                    ]));
                return "Trace settings saved.";
            });
        }
        if (s[1] == "clear" && !get)
            return act("/monitoring", { client.request("DELETE", "/api/v1/monitoring/traces"); return "Trace cleared."; });
        return Response.text("Not found", 404);
    }

    private Response workloadsRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        enum api = "/api/v1/workloads";
        if (s.length == 1 && get)
            return show("Workloads", "/workloads", () => workloadsView(client.request("GET", api ~ "/classes"),
                    client.request("GET", api ~ "/mappings"), client.me.can("manageWorkloads")));
        if (s.length == 2 && s[1] == "class") {
            if (get)
                return dialog({
                    JSONValue cls;
                    if (r["name"].length)
                        foreach (c; client.request("GET", api ~ "/classes").arrayNoRef)
                            if (field(c, "name") == r["name"])
                                cls = c;
                    return workloadClassDialog(cls);
                });
            return act("/workloads", {
                client.request("PUT", api ~ "/classes/" ~ seg(r["name"].strip), JSONValue([
                        "priority": JSONValue(number(r["priority"], 5)),
                        "statementTimeoutSeconds": JSONValue(number(r["timeout"])),
                        "statementMemoryLimitMb": JSONValue(number(r["memory"])),
                        "totalStatementLimit": JSONValue(number(r["limit"])),
                        "statementThreadLimit": JSONValue(number(r["threads"])),
                        "enabled": JSONValue(r.checked("enabled"))
                    ]));
                return "Workload class " ~ r["name"].strip ~ " saved.";
            });
        }
        if (s.length == 2 && s[1] == "mapping") {
            if (get)
                return dialog(() => workloadMappingDialog(client.request("GET", api ~ "/classes").arrayNoRef
                        .map!(c => field(c, "name")).array));
            return act("/workloads", {
                client.request("PUT", api ~ "/mappings/" ~ seg(r["name"].strip), JSONValue([
                        "workloadClass": JSONValue(r["class"]), "userName": JSONValue(r["user"].strip),
                        "roleName": JSONValue(r["role"].strip)
                    ]));
                return "Mapping " ~ r["name"].strip ~ " saved.";
            });
        }
        if (s.length == 4 && s[3] == "delete" && !get && (s[1] == "classes" || s[1] == "mappings"))
            return act("/workloads", {
                client.request("DELETE", api ~ "/" ~ s[1] ~ "/" ~ seg(s[2]));
                return (s[1] == "classes" ? "Workload class " : "Mapping ") ~ s[2] ~ " deleted.";
            });
        return Response.text("Not found", 404);
    }

    private Response viewsRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        if (s.length == 1)
            return get ? show("Calculation views", "/views", () => viewsView(client.request("GET", "/api/v1/views"),
                    client.me.can("manageViews")))
                : act("/views", {
                    client.request("POST", "/api/v1/views", viewBody(r));
                    return "Calculation view " ~ r["name"].strip ~ " created.";
                });
        if (get && s[1] == "new")
            return dialog(() => newViewDialog());
        if (s.length != 3)
            return Response.text("Not found", 404);
        auto name = s[1];
        auto path = "/api/v1/views/" ~ seg(name);
        if (get && s[2] == "preview")
            return dialog(() => viewPreviewDialog(name, client.request("GET", path ~ "/data?top=50")));
        if (get && s[2] == "sql")
            return dialog(() => infoDialog("SQL of " ~ name, pre(client.request("GET", path ~ "/sql")["sql"].str)));
        if (!get && s[2] == "delete")
            return act("/views", { client.request("DELETE", path); return "Calculation view " ~ name ~ " deleted."; });
        return Response.text("Not found", 404);
    }

    private Response bindingsRoutes(Request r, string[] s) {
        immutable get = r.method == "GET";
        if (s.length == 1 && get)
            return show("Bindings", "/bindings", () => bindingsView(client.request("GET", "/api/v1/bindings")));
        if (s.length == 1) {
            // Kein Redirect: die Zugangsdaten erscheinen genau einmal, auf dieser Antwort
            JSONValue created;
            string error;
            try
                created = client.request("POST", "/api/v1/bindings", JSONValue(["name": JSONValue(r["name"].strip),
                        "application": JSONValue(r["application"].strip), "role": JSONValue(r["role"].strip)]));
            catch (ApiError e) {
                if (e.status == 401 || !client.signedIn)
                    throw e;
                error = e.msg;
            }
            if (error.length) {
                flashErr = error;
                return Response.redirect("/bindings");
            }
            flashOk = "Application " ~ r["application"].strip ~ " bound.";
            return show("Bindings", "/bindings", () => bindingsView(client.request("GET", "/api/v1/bindings"),
                    created["credentials"]));
        }
        if (get && s[1] == "new")
            return dialog(() => bindDialog());
        if (!get && s.length == 3 && s[2] == "delete")
            return act("/bindings", {
                client.request("DELETE", "/api/v1/bindings/" ~ seg(s[1]));
                return "Binding " ~ s[1] ~ " removed.";
            });
        return Response.text("Not found", 404);
    }
}

/// Trennt an Semikolons außerhalb von 'Textliteralen' (wie die Konsole im Browser).
string[] splitStatements(string text) {
    string[] parts;
    size_t start;
    bool quoted;
    foreach (i, char c; text) {
        if (c == '\'')
            quoted = !quoted;
        else if (c == ';' && !quoted) {
            parts ~= text[start .. i];
            start = i + 1;
        }
    }
    parts ~= text[start .. $];
    string[] statements;
    foreach (p; parts)
        if (p.strip.length)
            statements ~= p.strip;
    return statements;
}

/// Vergleich in konstanter Zeit (der Schlüssel des Fensters).
private bool sameSecret(string a, string b) {
    if (a.length != b.length || b.length == 0)
        return false;
    ubyte diff;
    foreach (i; 0 .. a.length)
        diff |= a[i] ^ b[i];
    return diff == 0;
}

private void matching(string password, string confirm) {
    if (password != confirm)
        throw new ApiError(400, "The passwords don't match.");
}

private long number(string s, long fallback = 0) {
    auto t = s.strip;
    if (t.length == 0)
        return fallback;
    try
        return t.to!long;
    catch (Exception)
        throw new ApiError(400, "Not a number: " ~ t);
}

/// Formular „Neue Calculation View“ als JSON: Attribute `col[:LABEL]`, Kennzahlen `agg(col)[:LABEL]`.
JSONValue viewBody(const ref Request r) {
    import std.string : indexOf;

    JSONValue[] attrs, measures;
    foreach (a; r["attributes"].split(",")) {
        auto parts = a.strip.split(":");
        if (parts.length && parts[0].strip.length)
            attrs ~= JSONValue(["column": JSONValue(parts[0].strip), "label": JSONValue(parts.length > 1 ? parts[1].strip : "")]);
    }
    foreach (m; r["measures"].split(",")) {
        auto parts = m.strip.split(":");
        auto spec = parts.length ? parts[0].strip : "";
        auto open = spec.indexOf('(');
        if (open <= 0 || spec[$ - 1] != ')')
            throw new ApiError(400, "Invalid measure: " ~ m.strip ~ " (expected for example sum(amount))");
        measures ~= JSONValue(["aggregation": JSONValue(spec[0 .. open]), "column": JSONValue(spec[open + 1 .. $ - 1]),
                "label": JSONValue(parts.length > 1 ? parts[1].strip : "")]);
    }
    return JSONValue(["name": JSONValue(r["name"].strip), "label": JSONValue(r["label"].strip),
            "baseTable": JSONValue(r["base"].strip), "attributes": JSONValue(attrs), "measures": JSONValue(measures),
            "filter": JSONValue(r["filter"].strip)]);
}

unittest {
    import std.algorithm : canFind;

    static class Fake : IHttpTransport {
        string[] log;
        HttpReply[string] replies;

        HttpReply send(string method, string url, string[string], string body) @safe {
            auto key = method ~ " " ~ url["http://db:8080".length .. $];
            log ~= key;
            if (auto r = key in replies)
                return *r;
            return HttpReply(404, `{"statusMessage":"No route"}`);
        }
    }

    auto fake = new Fake;
    fake.replies["GET /api/v1/info"] = HttpReply(200, `{"mode":"multi","tenantLogin":true}`);
    fake.replies["POST /api/v1/auth/login"] = HttpReply(200, `{"token":"t1"}`);
    fake.replies["GET /api/v1/auth/me"] = HttpReply(200,
        `{"name":"ann","role":"admin","tenant":"acme","permissions":["manageAccess","viewLogs"],"tables":[]}`);
    fake.replies["GET /api/v1/logs"] = HttpReply(200, `[]`);
    fake.replies["GET /api/v1/users"] = HttpReply(200, `[{"name":"bob","role":"viewer","active":true}]`);
    fake.replies["DELETE /api/v1/users/bob"] = HttpReply(200, ``);
    fake.replies["GET /api/v1/tables"] = HttpReply(200, `["orders"]`);

    auto app = new AdminApp(fake, "http://db:8080", "secret");
    Request req(string method, string target, string form = "", string cookie = "hdbkey=secret") {
        auto r = parseHead(method ~ " " ~ target ~ " HTTP/1.1\r\nCookie: " ~ cookie);
        r.form = parseQuery(form);
        return r;
    }

    auto r = req("GET", "/users", "", "hdbkey=wrong");
    assert(app.handle(r).status == 403);
    r = req("GET", "/start?key=secret", "", "");
    auto started = app.handle(r);
    assert(started.status == 303 && started.headers["Set-Cookie"].canFind("HttpOnly; SameSite=Strict"));
    r = req("GET", "/assets/htmx.min.js", "", "");
    assert(app.handle(r).status == 200);

    r = req("GET", "/users");
    assert(app.handle(r).headers["Location"] == "/login"); // nicht angemeldet
    r = req("GET", "/login");
    assert(app.handle(r).body.canFind(`name="tenant"`));
    r = req("POST", "/login", "server=http%3A%2F%2Fdb%3A8080&tenant=acme&user=ann&password=pw");
    assert(app.handle(r).headers["Location"] == "/" && app.signedIn);

    r = req("GET", "/");
    assert(app.handle(r).headers["Location"] == "/tables");
    r = req("GET", "/users");
    auto users = app.handle(r).body;
    assert(users.canFind(`/users/bob/delete`) && users.canFind(`href="/users"`) && users.canFind("Administration"));
    r = req("POST", "/users/bob/delete");
    assert(app.handle(r).headers["Location"] == "/users");
    r = req("GET", "/users");
    assert(app.handle(r).body.canFind("User bob deleted."));
    r = req("GET", "/users");
    assert(!app.handle(r).body.canFind("User bob deleted.")); // Meldung nur einmal

    // Fehler des Servers erscheinen als Meldung, die Seite bleibt
    r = req("POST", "/users", "name=x&password=a&confirm=b");
    app.handle(r);
    r = req("GET", "/users");
    assert(app.handle(r).body.canFind("The passwords don&#39;t match."));

    // Abgelaufene Sitzung: ein Dialog-Fragment leitet per HX-Redirect zur Anmeldung
    fake.replies["GET /api/v1/users"] = HttpReply(401, `{"statusMessage":"Authentication required"}`);
    r = req("GET", "/users/bob/edit");
    r.headers["hx-request"] = "true";
    auto expired = app.handle(r);
    assert(expired.headers["HX-Redirect"] == "/login" && !app.signedIn);
    r = req("GET", "/login");
    assert(app.handle(r).body.canFind("Your session has ended"));

    // Fremde Herkunft wird abgewiesen
    r = req("POST", "/logout");
    r.headers["origin"] = "https://evil.example";
    assert(app.handle(r).status == 403);

    assert(splitStatements("BEGIN; INSERT INTO t VALUES ('a;b', 'it''s;'); COMMIT;")
        == ["BEGIN", "INSERT INTO t VALUES ('a;b', 'it''s;')", "COMMIT"]);
    assert(splitStatements(" ; ").length == 0);

    auto v = req("POST", "/views", "name=v&attributes=region,+product:Product&measures=sum(amount):Revenue");
    auto body = viewBody(v);
    assert(body["attributes"][1]["label"].str == "Product" && body["measures"][0]["aggregation"].str == "sum");
}
