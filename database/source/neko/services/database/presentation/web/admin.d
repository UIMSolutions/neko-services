module neko.services.database.presentation.web.admin;

import neko.services.database.ports;
import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.infrastructure.configuration;
import neko.services.database.presentation;
import vibe.d;
import neko.services.database.presentation.http.language : currentLanguage, localized;
import neko.services.database.presentation.rest.cloud : CloudUseCases;
import neko.services.database.presentation.web.cloud : CloudUi;
import neko.services.database.presentation.web.page;
version (unittest) import neko.services.database;
import neko.services.database.presentation.http.gate : currentClientAddress, currentPrincipal, sameSecret, sessionCookie;
import neko.services.database.domain.entities.user;
import neko.services.database.domain.types.value;
import core.time : MonoTime;
import std.datetime.systime : Clock;
import std.datetime.timezone : UTC;
import std.algorithm : all, any, canFind, filter, map, max, min, startsWith;
import std.array : array, join, replace;
import std.conv : to;
import std.exception : enforce;
import std.file : readText;
import std.format : format;
import std.string : icmp, indexOf, strip, toLower, toUpper;
import std.uni : isAlphaNum;
import vibe.data.json : Json, parseJsonString;
import vibe.http.common : Cookie, HTTPStatusException;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse, render;
import vibe.http.status : HTTPStatus;
import vibe.textfilter.urlencode : urlEncode;

@safe:

struct Cell {
    string text;
    bool isNull;
}

struct RowView {
    Cell[] cells;
    string match; // JSON-Array der Originalwerte, identifiziert die Zeile beim Bearbeiten und Löschen
}

struct ColumnInfo {
    string name;
    string type;
    string inputType;
    ColumnStats stats;
    string codeSize;
}

struct TableSummary {
    string name;
    string storage;
    size_t rows, deletedRows, deltaRows, columns;
    string codeSize;
}

struct DashboardView {
    TableSummary[] tables;
    size_t totalRows, totalDeleted, totalDelta;
    string totalSize;
    MergeStatus merge;
}

struct TableStatsView {
    TableSummary summary;
    ColumnInfo[] columns;
}

struct StatsView {
    DashboardView overview;
    TableStatsView[] tables;
    size_t totalColumns;
}

struct TableView {
    string name;
    string storage;
    bool canInsert, canUpdate, canDelete, canDrop; // Rolle im Mandanten oder Freigabe der Tabelle
    ColumnInfo[] columns;
    RowView[] rows;
    size_t live, deleted, matching;
    size_t page = 1, pageCount = 1, pageSize = defaultPageSize;
    string where, sort;
    bool desc;
    string queryError;

    /// Query-String dieser Ansicht mit anderer Seite und Sortierung.
    string query(size_t toPage, string bySort, bool byDesc) const {
        string[] parts = ["page=" ~ toPage.to!string, "size=" ~ pageSize.to!string];
        if (bySort.length)
            parts ~= ["sort=" ~ urlEncode(bySort), "dir=" ~ (byDesc ? "desc" : "asc")];
        if (where.length)
            parts ~= "where=" ~ urlEncode(where);
        return parts.join("&");
    }

    string pageUrl(size_t toPage) const {
        return "?" ~ query(toPage, sort, desc);
    }

    /// Erster Klick sortiert aufsteigend, jeder weitere dreht die Richtung um.
    string sortUrl(string column) const {
        return "?" ~ query(1, column, icmp(sort, column) == 0 && !desc);
    }

    string sortMark(string column) const {
        return icmp(sort, column) != 0 ? "" : (desc ? " ▼" : " ▲");
    }

    string backQuery() const {
        return query(page, sort, desc);
    }

    string exportUrl() const {
        return "/admin/tables/" ~ name ~ "/export?" ~ query(1, sort, desc);
    }

    string consoleUrl() const {
        return "/admin/sql?q=" ~ urlEncode(selectSql(name, where, sort, desc, pageSize, 0));
    }

    size_t firstRow() const {
        return rows.length ? (page - 1) * pageSize + 1 : 0;
    }

    size_t lastRow() const {
        return rows.length ? (page - 1) * pageSize + rows.length : 0;
    }
}

struct UsersView {
    UserRow[] users;
    string[] roles; // Namen aller Rollen des Bereichs
    bool tables; // Tabellenfreigaben gibt es nur in Mandanten
}

struct UserRow {
    string name, role;
    bool active, self;
    size_t grants;
}

struct RoleRow {
    string name, description;
    string[] permissions;
    string permissionList; // durch Leerzeichen getrennt, für das Bearbeiten im Dialog
    bool builtin;
    size_t users;
}

struct RolesView {
    RoleRow[] roles;
    string[] allowed; // Rechte, die in diesem Bereich vergeben werden können
    string tableOnly; // Rechte, die auch je Tabelle gelten, als Text
}

struct GrantsView {
    string user, role;
    GrantRow[] grants;
    string[] roles; // alle Rollen des Bereichs
    string[] tableRoles; // davon Rollen mit Tabellenrechten
    string[] tables; // bekannte Tabellen, als Vorschläge
    bool tenantArea; // Tabellenfreigaben gibt es nur in Mandanten
    bool hasExpired;
}

struct GrantRow {
    TableGrant grant;
    string state; // active, scheduled oder expired
}

struct NetworkView {
    string networksText; // eine Zeile je Netz
    string yourAddress;
}

struct TenantRow {
    string name, label;
    bool active;
    size_t users;
    size_t networkCount;
    string networksText; // eine Zeile je Netz
}

struct BackupRow {
    string name, label, created, size;
    long tables, rows;
    bool readable;
    string kind;
}

struct ConsoleStatement {
    string sql;
    string[] columns;
    Cell[][] rows;
    size_t totalRows;
    long affected;
    string message;
    string error;
    string elapsed;
}

struct ConsoleView {
    string input;
    string transaction; // offene Transaktion dieser Konsole
    ConsoleStatement[] results;
}

struct LoginView {
    string tenant, notice, error;
    bool single;
}

private class TableNotFound : Exception {
    this(string msg) {
        super(msg);
    }
}

private enum size_t defaultPageSize = 50;
private enum size_t maxPageSize = 500;
private enum size_t maxConsoleRows = 500;

/// Eingehender Adapter: Administrationsoberfläche (HTML) -> ISqlUseCase.
/// Anmeldung und Rechte prüfen SecurityGate und der ISqlUseCase-Dekorator; hier wird nur noch dargestellt.
final class SqlAdminUi {
    private ISqlUseCase sql;
    private IAccessUseCase access;
    private IBackupUseCase backups;
    private ITenantUseCase tenants;
    private IReplicationUseCase replication;
    private PageFrame frame;
    /// Import and export, logs, cloud functions and health; set before `register`. Pages without their port do not exist.
    IExchangeUseCase exchange;
    ILogUseCase logs;
    CloudUseCases cloud;
    IHealthUseCase health;
    /// Only one tenant: the login does not ask for it.
    bool singleTenant;
    string modeName = "multi";
    bool fiori;
    /// Desktop: there is no login; /admin/enter/<localKey> opens the console for the local user.
    string localKey;

    this(ISqlUseCase sql, IAccessUseCase access, IBackupUseCase backups, ITenantUseCase tenants,
        IReplicationUseCase replication) {
        this.replication = replication;
        this.sql = sql;
        this.access = access;
        this.backups = backups;
        this.tenants = tenants;
    }

    void register(URLRouter router) {
        frame = new PageFrame;
        frame.sql = sql;
        frame.replication = replication;
        frame.health = health;
        frame.modeName = modeName;
        frame.local = localKey.length > 0;
        frame.fiori = fiori;
        if (localKey.length)
            router.get("/admin/enter/:key", &enterLocal);
        // Systemadministratoren haben keine Daten: ihre Startseite ist die Mandantenliste
        router.any("/admin", &systemGuard);
        router.any("/admin/*", &systemGuard);
        router.get("/", &home);
        router.post("/admin/language", &frame.setLanguage);
        router.get("/admin/status", &status);
        if (localKey.length == 0) {
            router.get("/admin/login", &loginPage);
            router.post("/admin/login", &login);
            router.post("/admin/logout", &logout);
            router.post("/admin/account/password", &changePassword);
        }
        router.get("/admin/account", &account);
        if (exchange !is null) {
            router.get("/admin/data", &dataPage);
            router.get("/admin/data/export", &exportData);
            router.post("/admin/data/import", &importData);
        }
        if (logs !is null) {
            router.get("/admin/logs", &logPage);
            router.post("/admin/logs/:kind/settings", &configureLog);
        }
        if (cloud.monitoring !is null)
            new CloudUi(cloud, frame, sql).register(router);
        router.get("/admin/users", &users);
        router.post("/admin/users", &createUser);
        router.post("/admin/users/:user/update", &updateUser);
        router.post("/admin/users/:user/password", &resetPassword);
        router.post("/admin/users/:user/delete", &deleteUser);
        router.get("/admin/users/:user/grants", &grantsPage);
        router.post("/admin/users/:user/grants", &changeGrants);
        router.get("/admin/roles", &rolesPage);
        router.get("/admin/network", &networkPage);
        router.post("/admin/network", &saveNetwork);
        router.post("/admin/tenants/:tenant/networks", &setTenantNetworks);
        router.post("/admin/roles", &saveRole);
        router.post("/admin/roles/:role/delete", &deleteRole);
        router.get("/admin/tenants", &tenantList);
        router.post("/admin/tenants", &createTenant);
        router.post("/admin/tenants/:tenant/update", &updateTenant);
        router.post("/admin/tenants/:tenant/delete", &deleteTenant);
        router.get("/admin/replication", &replicationPage);
        router.post("/admin/replication", &configureReplica);
        router.post("/admin/replication/stop", &stopReplica);
        router.post("/admin/replication/resync", &resyncReplica);
        router.get("/admin/backups", &backupList);
        router.post("/admin/backups", &createBackup);
        router.post("/admin/backups/upload", &uploadBackup);
        router.post("/admin/backups/schedule", &updateSchedule);
        router.post("/admin/backups/retention", &updateRetention);
        router.get("/admin/backups/:backup/download", &downloadBackup);
        router.post("/admin/backups/:backup/restore", &restoreBackup);
        router.post("/admin/backups/:backup/delete", &deleteBackup);
        router.get("/admin", &dashboard);
        router.get("/admin/stats", &statistics);
        router.get("/admin/help", &help);
        router.post("/admin/merge", &merge);
        router.post("/admin/checkpoint", &checkpoint);
        router.get("/admin/sql", &console);
        router.post("/admin/sql", &runConsole);
        router.post("/admin/tables", &createTable);
        router.get("/admin/tables/:name", &table);
        router.get("/admin/tables/:name/export", &exportCsv);
        router.post("/admin/tables/:name/rows", &insertRow);
        router.post("/admin/tables/:name/rows/update", &updateRow);
        router.post("/admin/tables/:name/rows/delete", &deleteRow);
        router.post("/admin/tables/:name/truncate", &truncateTable);
        router.post("/admin/tables/:name/drop", &dropTable);
    }

    private void home(HTTPServerRequest req, HTTPServerResponse res) {
        res.redirect("/admin");
    }

    private void systemGuard(HTTPServerRequest req, HTTPServerResponse res) {
        if (currentPrincipal().isSystem && isTenantDataPath(req.requestPath.toString))
            res.redirect("/admin/tenants");
    }

    private AdminPage pageFor(HTTPServerRequest req, string title, string active, string help = "") {
        return frame.page(req, title, active, help);
    }

    private void renderError(HTTPServerRequest req, HTTPServerResponse res, HTTPStatus status, string message) {
        frame.error(req, res, status, message);
    }

    private void act(HTTPServerRequest req, HTTPServerResponse res, lazy string target, string delegate() @safe work) {
        frame.act(req, res, target, work);
    }

    /// The only way into the desktop: the window opens this address once.
    private void enterLocal(HTTPServerRequest req, HTTPServerResponse res) {
        if (!sameSecret(req.params["key"], localKey))
            throw new HTTPStatusException(HTTPStatus.forbidden, "This address is not valid");
        auto cookie = res.setCookie(sessionCookie, localKey, "/admin", Cookie.Encoding.none);
        cookie.httpOnly = true;
        cookie.sameSite = Cookie.SameSite.strict;
        res.redirect("/admin");
    }

    /// Part of the right sidebar, loaded and refreshed by htmx.
    private void status(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "Status", "");
        auto report = health is null ? HealthReport.init : health.ready();
        auto merge = page.isSystem ? MergeStatus.init : sql.mergeStatus();
        res.render!("panel_status.dt", page, report, merge);
    }

    private void dataPage(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "Import and export", "data",
            "Files contain only what your role may see. An import is one transaction: if one row fails, nothing changes.");
        auto formats = exchange.formats();
        res.render!("data.dt", page, formats);
    }

    private void exportData(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            string[] tables;
            foreach (t; req.query.getAll("table"))
                if (t.length)
                    tables ~= t;
            auto r = exchange.exportTables(req.query.get("format", "json"), tables);
            res.headers["Content-Disposition"] = `attachment; filename="` ~ r.fileName ~ `"`;
            res.writeBody(r.content, r.contentType);
        });
    }

    private void importData(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/data", {
            auto file = "file" in req.files;
            enforce(file !is null, "Choose a file");
            ImportRequest r;
            r.format = req.form.get("format", "");
            if (r.format.length == 0)
                r.format = formatOfFile(file.filename.name);
            r.content = readText(file.tempPath.toString);
            r.table = req.form.get("table", "");
            r.mode = req.form.get("mode", "") == "replace" ? ImportMode.replace : ImportMode.append;
            r.dryRun = req.form.get("dryRun", "") == "1";
            auto report = exchange.importTables(r);
            size_t rows;
            foreach (t; report.tables)
                rows += t.rows;
            return (report.dryRun ? "Check passed, nothing was changed: " : "Import finished: ") ~ rows.to!string ~ " rows in "
                ~ report.tables.length.to!string ~ " tables";
        });
    }

    private void logPage(HTTPServerRequest req, HTTPServerResponse res) {
        frame.show(req, res, {
            auto me = currentPrincipal();
            auto known = logs.logs(me);
            LogQuery q;
            q.kind = known.length ? known[0].kind : LogKind.audit;
            auto wanted = req.query.get("kind", "");
            if (wanted.length)
                q.kind = parseLogKind(wanted);
            q.text = req.query.get("text", "").strip;
            auto severity = req.query.get("severity", "");
            if (severity.length)
                q.minSeverity = parseSeverity(severity);
            q.limit = 100;
            try
                q.before = req.query.get("before", "0").to!ulong;
            catch (Exception) {
            }
            auto entries = logs.read(me, q);
            LogInfo current;
            foreach (i; known)
                if (i.kind == q.kind)
                    current = i;
            string[] kinds = known.map!(i => i.kind.to!string).array;
            string kind = q.kind.to!string;
            string nextQuery = entries.entries.length == q.limit ? "kind=" ~ kind ~ "&text=" ~ urlEncode(q.text) ~ "&severity="
                ~ urlEncode(severity) ~ "&before=" ~ entries.entries[$ - 1].id.to!string : "";
            auto page = pageFor(req, "Logs", "logs", "The audit log records who did what. Settings apply to your own area.");
            res.render!("logs.dt", page, entries, current, kinds, kind, severity, q, nextQuery);
        });
    }

    private void configureLog(HTTPServerRequest req, HTTPServerResponse res) {
        auto kind = req.params["kind"];
        act(req, res, "/admin/logs", {
            auto me = currentPrincipal();
            auto next = logs.settings(me, parseLogKind(kind));
            next.enabled = req.form.get("enabled", "") == "1";
            next.minSeverity = parseSeverity(req.form.get("minSeverity", ""));
            next.retentionDays = req.form.get("retentionDays", "").to!int;
            next.maxEntries = req.form.get("maxEntries", "").to!size_t;
            logs.configure(me, parseLogKind(kind), next, currentClientAddress());
            return "Settings saved";
        });
    }

    private void loginPage(HTTPServerRequest req, HTTPServerResponse res) {
        if (currentPrincipal().authenticated)
            return res.redirect("/admin");
        // a fixed text instead of one from the query: the page is public and must not show messages of others
        LoginView view;
        view.notice = "changed" in req.query ? "Password changed. Please sign in again." : "";
        view.tenant = req.cookies.get(tenantCookie, "");
        if (!isPlainTenant(view.tenant))
            view.tenant = "";
        showLogin(res, view);
    }

    private void showLogin(HTTPServerResponse res, LoginView view) {
        AdminPage page;
        page.lang = currentLanguage;
        page.title = page.t("Sign in");
        page.path = "/admin/login";
        view.single = singleTenant;
        res.render!("login.dt", page, view);
    }

    private void login(HTTPServerRequest req, HTTPServerResponse res) {
        LoginResult session;
        LoginView view;
        view.tenant = req.form.get("tenant", "").strip;
        try
            session = access.login(view.tenant, req.form.get("user", ""), req.form.get("password", ""), currentClientAddress());
        catch (AuthenticationRequired e) {
            view.error = e.msg;
            res.statusCode = HTTPStatus.unauthorized;
            return showLogin(res, view);
        } catch (AccessDenied e) { // network not allowed
            view.error = e.msg;
            res.statusCode = HTTPStatus.forbidden;
            return showLogin(res, view);
        }
        // Nur zum Vorausfüllen des Formulars, kein Geheimnis
        auto remembered = res.setCookie(tenantCookie, session.principal.tenant, "/admin", Cookie.Encoding.none);
        remembered.httpOnly = true;
        remembered.sameSite = Cookie.SameSite.strict;
        remembered.maxAge = 365 * 24 * 3600;
        auto cookie = res.setCookie(sessionCookie, session.token, "/admin", Cookie.Encoding.none);
        cookie.httpOnly = true;
        cookie.sameSite = Cookie.SameSite.strict;
        cookie.maxAge = session.expiresInSeconds;
        cookie.secure = req.tls || req.headers.get("X-Forwarded-Proto", "") == "https";
        res.redirect("/admin");
    }

    private void logout(HTTPServerRequest req, HTTPServerResponse res) {
        access.logout(req.cookies.get(sessionCookie, ""));
        res.setCookie(sessionCookie, null, "/admin");
        res.redirect("/admin/login");
    }

    private void account(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "My account", "account");
        res.render!("account.dt", page);
    }

    /// Ein neues Passwort beendet alle Sitzungen, auch diese.
    private void changePassword(HTTPServerRequest req, HTTPServerResponse res) {
        try
            access.changeOwnPassword(currentPrincipal(), req.form.get("current", ""), matchingPasswords(req));
        catch (Exception e)
            return res.redirect("/admin/account?err=" ~ urlEncode(e.msg));
        res.setCookie(sessionCookie, null, "/admin");
        res.redirect("/admin/login?changed=1");
    }

    private void tenantList(HTTPServerRequest req, HTTPServerResponse res) {
        TenantRow[] rows;
        try {
            foreach (t; tenants.listTenants(currentPrincipal()))
                rows ~= TenantRow(t.name, t.label, t.active, t.users, t.networks.length, t.networks.join("\n"));
        } catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        auto page = pageFor(req, "Tenants", "tenants",
            "Each tenant has its own tables, users and backups. System administrators can't see tenant data.");
        res.render!("tenants.dt", page, rows);
    }

    private void createTenant(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/tenants", {
            auto t = tenants.createTenant(currentPrincipal(), req.form.get("tenant", ""), req.form.get("label", ""),
                req.form.get("user", ""), matchingPasswords(req));
            return "Tenant " ~ t.name ~ " created";
        });
    }

    private void updateTenant(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/tenants", {
            auto t = tenants.updateTenant(currentPrincipal(), req.params["tenant"], req.form.get("label", ""),
                req.form.get("active", "") == "1");
            return "Tenant " ~ t.name ~ (t.active ? " updated" : " deactivated. All its sessions have ended.");
        });
    }

    private void deleteTenant(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/tenants", {
            tenants.deleteTenant(currentPrincipal(), req.params["tenant"]);
            return "Tenant " ~ req.params["tenant"] ~ " deleted";
        });
    }

    private void users(HTTPServerRequest req, HTTPServerResponse res) {
        auto me = currentPrincipal();
        UsersView view;
        try {
            foreach (u; access.listUsers(me))
                view.users ~= UserRow(u.name, u.role, u.active, u.name == me.name, u.grants.length);
            view.roles = access.listRoles(me).map!(r => r.name).array;
        } catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        view.tables = !me.isSystem;
        auto page = pageFor(req, "Users", "users",
            "A user's role applies to all tables. Additional roles can be limited to one table and to a time.");
        res.render!("users.dt", page, view);
    }

    private void createUser(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/users", {
            auto u = access.createUser(currentPrincipal(), req.form.get("user", ""), matchingPasswords(req),
                req.form.get("role", ""));
            return "User " ~ u.name ~ " created";
        });
    }

    private void updateUser(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/users", {
            auto u = access.updateUser(currentPrincipal(), req.params["user"], req.form.get("role", ""),
                req.form.get("active", "") == "1");
            return "User " ~ u.name ~ " updated";
        });
    }

    private void resetPassword(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/users", {
            access.resetPassword(currentPrincipal(), req.params["user"], matchingPasswords(req));
            return "Password reset for " ~ req.params["user"];
        });
    }

    private void deleteUser(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/users", {
            access.deleteUser(currentPrincipal(), req.params["user"]);
            return "User " ~ req.params["user"] ~ " deleted";
        });
    }

    private void grantsPage(HTTPServerRequest req, HTTPServerResponse res) {
        auto me = currentPrincipal();
        GrantsView view;
        try {
            auto name = req.params["user"].toLower;
            bool found;
            auto now = Clock.currTime(UTC());
            foreach (u; access.listUsers(me))
                if (u.name == name) {
                    view.user = u.name;
                    view.role = u.role;
                    foreach (g; u.grants) {
                        view.grants ~= GrantRow(g, g.stateAt(now));
                        view.hasExpired = view.hasExpired || view.grants[$ - 1].state == "expired";
                    }
                    found = true;
                }
            if (!found)
                return renderError(req, res, HTTPStatus.notFound, "User not found: " ~ name);
            view.tenantArea = !me.isSystem;
            foreach (r; access.listRoles(me)) {
                view.roles ~= r.name;
                if (!(PermissionSet.parse(r.permissions) & tablePermissions).empty)
                    view.tableRoles ~= r.name;
            }
        } catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        if (view.tenantArea)
            try
                view.tables = sql.listTables(); // nur Vorschläge: Freigaben dürfen auch noch fehlende Tabellen nennen
            catch (Exception) {
            }
        auto page = pageFor(req, "Additional roles", "users");
        res.render!("grants.dt", page, view);
    }

    /// Hinzufügen oder Entfernen einer Freigabe; gespeichert wird immer die ganze Liste.
    private void changeGrants(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = req.params["user"].toLower;
        act(req, res, "/admin/users/" ~ name ~ "/grants", {
            auto me = currentPrincipal();
            TableGrant[] grants;
            foreach (u; access.listUsers(me))
                if (u.name == name)
                    grants = u.grants;
            auto table = req.form.get("table", "").strip.toLower;
            auto role = req.form.get("role", "").strip.toLower;
            auto scope_ = table.length ? " on table " ~ table : " in the whole " ~ (me.isSystem ? "system area" : "tenant");
            switch (req.form.get("action", "")) {
            case "remove":
                auto from = req.form.get("from", ""), until = req.form.get("until", "");
                grants = grants.filter!(g => !(g.table == table && g.role == role && g.from == from && g.until == until)).array;
                access.setGrants(me, name, grants);
                return "Removed role " ~ role ~ scope_;
            case "purge":
                auto now = Clock.currTime(UTC());
                auto before = grants.length;
                grants = grants.filter!(g => g.stateAt(now) != "expired").array;
                access.setGrants(me, name, grants);
                return (before - grants.length).to!string ~ " expired grant(s) removed";
            default:
                auto grant = TableGrant(table, role, req.form.get("from", ""), req.form.get("until", ""));
                access.setGrants(me, name, grants ~ grant);
                return "Granted role " ~ role ~ scope_ ~ (grant.until.length ? " until " ~ normalizeInstant(grant.until) : "");
            }
        });
    }

    private void networkPage(HTTPServerRequest req, HTTPServerResponse res) {
        NetworkView view;
        try
            view.networksText = tenants.ownNetworks(currentPrincipal()).join("\n");
        catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        view.yourAddress = currentClientAddress();
        auto page = pageFor(req, "Allowed networks", "network",
            "An empty list allows all addresses. A list that leaves out your current address is refused.");
        res.render!("network.dt", page, view);
    }

    /// Eine Adresse oder ein Netz je Zeile; Kommas gehen auch.
    private void saveNetwork(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/network", {
            auto list = tenants.setOwnNetworks(currentPrincipal(), networkLines(req.form.get("networks", "")),
                currentClientAddress());
            return list.length ? "Allowed networks saved (" ~ list.length.to!string ~ ")" : "Network restriction removed";
        });
    }

    private void setTenantNetworks(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/tenants", {
            auto t = tenants.setTenantNetworks(currentPrincipal(), req.params["tenant"], networkLines(req.form.get("networks", "")));
            return "Allowed networks of " ~ t.name ~ (t.networks.length ? " saved" : " removed");
        });
    }

    private void rolesPage(HTTPServerRequest req, HTTPServerResponse res) {
        auto me = currentPrincipal();
        RolesView view;
        try {
            foreach (r; access.listRoles(me))
                view.roles ~= RoleRow(r.name, r.description, r.permissions, r.permissions.join(" "), r.builtin, r.users);
        } catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        view.allowed = allowedPermissions(me.tenant).names;
        view.tableOnly = tablePermissions.names.join(", ");
        auto page = pageFor(req, "Roles", "roles",
            "A role is a set of permissions. Changes apply at once, also to users who are signed in.");
        res.render!("roles.dt", page, view);
    }

    private void saveRole(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/roles", {
            string[] permissions;
            foreach (p; req.form.getAll("permission"))
                permissions ~= p;
            auto r = access.saveRole(currentPrincipal(), req.form.get("role", ""), req.form.get("description", ""), permissions);
            return "Role " ~ r.name ~ " saved";
        });
    }

    private void deleteRole(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/roles", {
            access.deleteRole(currentPrincipal(), req.params["role"]);
            return "Role " ~ req.params["role"] ~ " deleted";
        });
    }

    private void replicationPage(HTTPServerRequest req, HTTPServerResponse res) {
        ReplicationStatus status;
        try
            status = replication.replicationStatus();
        catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        auto page = pageFor(req, "Replication", "replication",
            "A replica copies all tables of a tenant on another server and keeps them up to date. It is read-only.");
        res.render!("replication.dt", page, status);
    }

    private void configureReplica(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/replication", {
            ReplicationConfig config;
            config.url = req.form.get("url", "");
            config.tenant = req.form.get("tenant", "");
            config.user = req.form.get("user", "");
            config.password = req.form.get("password", "");
            try
                config.intervalSeconds = req.form.get("interval", "2").to!int;
            catch (Exception)
                throw new Exception("The interval must be a whole number of seconds");
            replication.configureReplica(config);
            return "Replication started. The first run replaces all tables of this tenant.";
        });
    }

    private void stopReplica(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/replication", {
            replication.stopReplica();
            return "Replication stopped. This tenant keeps its data and accepts changes again.";
        });
    }

    private void resyncReplica(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/replication", {
            replication.resyncReplica();
            return "A full sync starts with the next run";
        });
    }

    private void backupList(HTTPServerRequest req, HTTPServerResponse res) {
        BackupRow[] rows;
        BackupSchedule schedule;
        try {
            foreach (b; backups.list())
                rows ~= BackupRow(b.name, b.label, b.created, humanSize(b.size), b.tables, b.rows, b.readable, b.kind);
            schedule = backups.schedule();
        } catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        auto page = pageFor(req, "Backups", "backups",
            "A backup contains all tables from every storage type, but no users. Restoring saves the current state first.");
        res.render!("backups.dt", page, rows, schedule);
    }

    private void updateSchedule(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", {
            backups.updateSchedule(req.form.get("enabled", "") == "1", req.form.get("intervalHours", "").to!int,
                req.form.get("keepScheduled", "").to!int, req.form.get("keepSafety", "").to!int);
            return "Schedule saved";
        });
    }

    private void updateRetention(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", {
            auto days = backups.updateRetention(req.form.get("retentionDays", "").to!int).retentionDays;
            return days ? "Automatic backups are kept for " ~ days.to!string ~ " days" : "Automatic backups are kept by count only";
        });
    }

    private void createBackup(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", () => "Backup " ~ backups.create(req.form.get("label", "")).name ~ " created");
    }

    private void uploadBackup(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", {
            requirePermission(currentPrincipal(), Permission.manageBackups); // vor dem Lesen der Datei
            auto file = "file" in req.files;
            enforce(file !is null, "Choose a backup file");
            return "Backup " ~ backups.upload(readText(file.tempPath.toString)).name ~ " uploaded";
        });
    }

    private void downloadBackup(HTTPServerRequest req, HTTPServerResponse res) {
        string content;
        try
            content = backups.download(req.params["backup"]);
        catch (AccessDenied e)
            return renderError(req, res, HTTPStatus.forbidden, e.msg);
        catch (BackupNotFound e)
            return renderError(req, res, HTTPStatus.notFound, e.msg);
        res.headers["Content-Disposition"] = `attachment; filename="` ~ req.params["backup"] ~ `"`;
        res.writeBody(content, "application/octet-stream");
    }

    private void restoreBackup(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", {
            auto safety = backups.restore(req.params["backup"]);
            return "Database restored. The previous state is saved as " ~ safety.name;
        });
    }

    private void deleteBackup(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin/backups", {
            backups.remove(req.params["backup"]);
            return "Backup deleted";
        });
    }

    private void dashboard(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "Dashboard", "dashboard",
            "Key figures for every table. A delta merge moves new rows into the compressed main store.");
        DashboardView view;
        view.merge = sql.mergeStatus();
        try
            addTotals(view, sql.stats());
        catch (Exception e)
            page.err = e.msg;
        res.render!("dashboard.dt", page, view);
    }

    private void statistics(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "Statistics", "stats",
            "Each column has a sorted, compressed main store and a small delta store that takes new rows.");
        StatsView view;
        view.overview.merge = sql.mergeStatus();
        try {
            auto all = sql.stats();
            addTotals(view.overview, all);
            foreach (i, t; all) {
                view.tables ~= TableStatsView(view.overview.tables[i], t.columns.map!(c => columnInfo(c)).array);
                view.totalColumns += t.columns.length;
            }
        } catch (Exception e)
            page.err = e.msg;
        res.render!("stats.dt", page, view);
    }

    private void help(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "Help", "help");
        res.render!("help.dt", page);
    }

    private void merge(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin", () => sql.mergeDeltaAsync() ? "Delta merge started" : "A delta merge is already running");
    }

    private void checkpoint(HTTPServerRequest req, HTTPServerResponse res) {
        act(req, res, "/admin", {
            sql.checkpoint();
            return "Checkpoint written";
        });
    }

    private void createTable(HTTPServerRequest req, HTTPServerResponse res) {
        string target = "/admin";
        act(req, res, target, {
            auto name = req.form.get("table", "").strip;
            auto stmt = createTableSql(name, req.form.getAll("col_name"), req.form.getAll("col_type"),
                req.form.get("storage", ""));
            sql.execute(stmt);
            target = "/admin/tables/" ~ name.toLower;
            return "Table " ~ name ~ " created";
        });
    }

    private void table(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        TableStats stats;
        try
            stats = statsOf(name);
        catch (TableNotFound e)
            return renderError(req, res, HTTPStatus.notFound, e.msg);
        catch (Exception e)
            return renderError(req, res, HTTPStatus.conflict, e.msg); // gesperrt

        auto page = pageFor(req, stats.table, "table:" ~ stats.table.toLower,
            "Tables have no primary key: editing or deleting a row affects every row with identical values.");
        TableView view;
        view.name = stats.table.toLower;
        view.storage = storageName(stats.storage);
        view.live = stats.rows;
        view.deleted = stats.deletedRows;
        view.columns = stats.columns.map!(columnInfo).array;
        view.where = req.query.get("where", "").strip;
        view.pageSize = min(max(numberParam(req, "size", defaultPageSize), 1), maxPageSize);
        view.desc = req.query.get("dir", "") == "desc";
        auto sort = req.query.get("sort", "");
        if (stats.columns.any!(c => icmp(c.name, sort) == 0))
            view.sort = sort;

        try {
            auto count = "SELECT COUNT(*) FROM " ~ view.name
                ~ (view.where.length ? " WHERE " ~ view.where : "");
            view.matching = sql.execute(count).rows[0][0].get!long.to!size_t;
            view.pageCount = max(1, (view.matching + view.pageSize - 1) / view.pageSize);
            view.page = min(max(numberParam(req, "page", 1), 1), view.pageCount);
            auto r = sql.execute(selectSql(view.name, view.where, view.sort, view.desc,
                view.pageSize, (view.page - 1) * view.pageSize));
            view.rows = r.rows.map!(rowView).array;
        } catch (Exception e)
            view.queryError = e.msg;
        auto me = currentPrincipal();
        view.canInsert = me.can(Permission.insert, view.name);
        view.canUpdate = me.can(Permission.update, view.name);
        view.canDelete = me.can(Permission.delete_, view.name);
        view.canDrop = me.can(Permission.drop, view.name);
        res.render!("table_view.dt", page, view);
    }

    private void exportCsv(HTTPServerRequest req, HTTPServerResponse res) {
        string name, csv;
        try {
            name = tableParam(req);
            auto stats = statsOf(name);
            auto sort = req.query.get("sort", "");
            if (!stats.columns.any!(c => icmp(c.name, sort) == 0))
                sort = "";
            auto r = sql.execute(selectSql(name, req.query.get("where", "").strip, sort,
                req.query.get("dir", "") == "desc", 0, 0));
            csv = toCsv(r.columns, r.rows);
        } catch (Exception e)
            return renderError(req, res, HTTPStatus.badRequest, e.msg);
        res.headers["Content-Disposition"] = `attachment; filename="` ~ name ~ `.csv"`;
        res.writeBody(csv, "text/csv; charset=utf-8");
    }

    private void insertRow(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        act(req, res, tablePath(name), {
            auto cols = statsOf(name).columns;
            sql.execute("INSERT INTO " ~ name ~ " VALUES (" ~ formLiterals(req, cols).join(", ") ~ ")");
            return "Row inserted";
        });
    }

    private void updateRow(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        act(req, res, tablePath(name), {
            auto cols = statsOf(name).columns;
            auto lits = formLiterals(req, cols);
            string[] assignments;
            foreach (i, c; cols)
                assignments ~= c.name ~ " = " ~ lits[i];
            auto r = sql.execute("UPDATE " ~ name ~ " SET " ~ assignments.join(", ")
                ~ " WHERE " ~ rowPredicate(cols, req.form.get("match", "")));
            return rowCount(r.affected) ~ " updated";
        });
    }

    private void deleteRow(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        act(req, res, tablePath(name), {
            auto cols = statsOf(name).columns;
            auto r = sql.execute("DELETE FROM " ~ name ~ " WHERE " ~ rowPredicate(cols, req.form.get("match", "")));
            return rowCount(r.affected) ~ " deleted";
        });
    }

    private void truncateTable(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        act(req, res, tablePath(name), () => rowCount(sql.execute("DELETE FROM " ~ name).affected) ~ " deleted");
    }

    private void dropTable(HTTPServerRequest req, HTTPServerResponse res) {
        auto name = tableParam(req);
        act(req, res, "/admin", {
            sql.execute("DROP TABLE " ~ name);
            return "Table " ~ name ~ " dropped";
        });
    }

    private void console(HTTPServerRequest req, HTTPServerResponse res) {
        auto page = pageFor(req, "SQL Console", "sql",
            "Separate statements with a semicolon. Execution stops at the first error. BEGIN stays open across runs until COMMIT or ROLLBACK.");
        ConsoleView view;
        view.input = req.query.get("q", "");
        res.render!("sql_console.dt", page, view);
    }

    /// Führt die Anweisungen nacheinander aus und stoppt beim ersten Fehler.
    /// Die Transaktions-Id wandert im Formular mit, damit BEGIN auch über mehrere Aufrufe trägt.
    private void runConsole(HTTPServerRequest req, HTTPServerResponse res) {
        ConsoleView view;
        view.input = req.form.get("statement", "");
        view.transaction = req.form.get("transaction", "");
        foreach (stmt; splitStatements(view.input)) {
            ConsoleStatement item;
            item.sql = stmt;
            immutable verb = stmt.toUpper;
            immutable ends = verb.startsWith("COMMIT") || verb.startsWith("ROLLBACK");
            immutable begin = MonoTime.currTime;
            try {
                auto r = sql.executeIn(view.transaction, stmt);
                item.columns = r.columns;
                item.totalRows = r.rows.length;
                item.rows = r.rows[0 .. min(r.rows.length, maxConsoleRows)]
                    .map!(row => row.map!(cell).array).array;
                item.affected = r.affected;
                item.message = r.message;
                if (r.transaction.length)
                    view.transaction = r.transaction;
            } catch (Exception e)
                item.error = e.msg;
            item.elapsed = format("%.2f ms", (MonoTime.currTime - begin).total!"usecs" / 1000.0);
            if (ends)
                view.transaction = ""; // auch im Fehlerfall: die Transaktion ist dann abgelaufen oder beendet
            view.results ~= item;
            if (item.error.length)
                break;
        }
        auto page = pageFor(req, "SQL Console", "sql",
            "Separate statements with a semicolon. Execution stops at the first error. BEGIN stays open across runs until COMMIT or ROLLBACK.");
        res.render!("sql_console.dt", page, view);
    }

    private TableStats statsOf(string name) {
        foreach (t; sql.stats())
            if (icmp(t.table, name) == 0)
                return t;
        throw new TableNotFound("Table not found: " ~ name);
    }
}

private enum tenantCookie = "hdb_tenant";

/// Seiten mit Mandantendaten. Systemadministratoren werden von dort zur Mandantenliste geleitet.
bool isTenantDataPath(string path) @safe {
    import std.algorithm : any;

    if (path == "/admin")
        return true;
    return ["/admin/stats", "/admin/sql", "/admin/merge", "/admin/checkpoint", "/admin/tables", "/admin/backups",
        "/admin/replication", "/admin/network", "/admin/data", "/admin/assistant", "/admin/monitoring", "/admin/advisors",
        "/admin/workloads", "/admin/views", "/admin/dataproducts", "/admin/bindings"]
        .any!(p => path == p || path.startsWith(p ~ "/"));
}

/// Was aus dem Cookie ins Formular darf: nur, was ein Mandantenname sein kann.
private bool isPlainTenant(string value) {
    try
        return value.length == 0 || validTenantName(value) == value;
    catch (Exception)
        return false;
}

/// Format by the file name; the form can name another one.
string formatOfFile(string name) @safe {
    import std.path : extension;

    switch (name.extension.toLower) {
    case ".yaml", ".yml":
        return "yaml";
    case ".csv":
        return "csv";
    default:
        return "json";
    }
}

private string[] networkLines(string text) {
    import std.array : split;
    import std.regex : regex, splitter;

    return text.splitter(regex(`[\s,]+`)).filter!(e => e.length).array;
}

private string matchingPasswords(HTTPServerRequest req) {
    auto password = req.form.get("password", "");
    enforce(password == req.form.get("confirm", ""), "Passwords do not match");
    return password;
}

private string tablePath(string name) {
    return "/admin/tables/" ~ name;
}

private string tableParam(HTTPServerRequest req) {
    auto name = req.params["name"];
    if (!isIdentifier(name))
        throw new HTTPStatusException(HTTPStatus.notFound, "Invalid table name");
    return name.toLower;
}

private size_t numberParam(HTTPServerRequest req, string key, size_t fallback) {
    try
        return req.query.get(key, "").to!size_t;
    catch (Exception)
        return fallback;
}

/// Literale aus den Formularfeldern v0, v1, ...; das Feld n<i> steht für NULL.
private string[] formLiterals(HTTPServerRequest req, ColumnStats[] cols) {
    string[] lits;
    foreach (i, c; cols) {
        auto key = i.to!string;
        lits ~= req.form.get("n" ~ key, "").length ? "NULL"
            : toSqlLiteral(valueFromInput(c.type, req.form.get("v" ~ key, "")));
    }
    return lits;
}

private string rowCount(long n) {
    return n.to!string ~ (n == 1 ? " row" : " rows");
}

/// Kennzahlen je Tabelle und Summen für Dashboard und Statistik.
private void addTotals(ref DashboardView view, TableStats[] all) {
    size_t totalBytes;
    foreach (t; all) {
        auto s = summarize(t);
        view.tables ~= s;
        view.totalRows += s.rows;
        view.totalDeleted += s.deletedRows;
        view.totalDelta += s.deltaRows;
        foreach (c; t.columns)
            totalBytes += c.mainCodeBytes;
    }
    view.totalSize = humanSize(totalBytes);
}

private TableSummary summarize(TableStats t) {
    TableSummary s;
    s.name = t.table.toLower;
    s.storage = storageName(t.storage);
    s.rows = t.rows;
    s.deletedRows = t.deletedRows;
    s.columns = t.columns.length;
    size_t bytes;
    foreach (c; t.columns) {
        s.deltaRows = max(s.deltaRows, c.deltaRows);
        bytes += c.mainCodeBytes;
    }
    s.codeSize = humanSize(bytes);
    return s;
}

private ColumnInfo columnInfo(ColumnStats c) {
    return ColumnInfo(c.name, typeName(c.type), inputTypeOf(c.type), c, humanSize(c.mainCodeBytes));
}

private string inputTypeOf(ColumnType type) {
    return isIntegerType(type) ? "integer" : isNumeric(type) ? "number" : "text";
}

private Cell cell(Value v) {
    return Cell(valueText(v), isNull(v));
}

private RowView rowView(Value[] row) {
    auto match = Json.emptyArray;
    foreach (v; row)
        match ~= isNull(v) ? Json(null) : Json(valueText(v));
    return RowView(row.map!(cell).array, match.toString());
}

string humanSize(size_t bytes) {
    if (bytes < 1024)
        return bytes.to!string ~ " B";
    if (bytes < 1024 * 1024)
        return format("%.1f KB", bytes / 1024.0);
    return format("%.1f MB", bytes / (1024.0 * 1024.0));
}

unittest {
    assert(humanSize(512) == "512 B" && humanSize(2048) == "2.0 KB");

    assert(isTenantDataPath("/admin") && isTenantDataPath("/admin/sql") && isTenantDataPath("/admin/tables/t/rows"));
    assert(isTenantDataPath("/admin/backups/x.hdbbak/download") && isTenantDataPath("/admin/merge"));
    assert(!isTenantDataPath("/admin/tenants") && !isTenantDataPath("/admin/users") && !isTenantDataPath("/admin/account"));
    assert(!isTenantDataPath("/admin/login") && !isTenantDataPath("/admin/help") && !isTenantDataPath("/admin/sqlx"));
    assert(isPlainTenant("") && isPlainTenant("acme") && !isPlainTenant("<x>") && !isPlainTenant("ACME"));
}
