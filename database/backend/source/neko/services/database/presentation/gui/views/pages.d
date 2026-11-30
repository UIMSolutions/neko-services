/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Seiten des Admin-Clients für Daten, Benutzer, Sicherungen, Mandanten und Protokolle. Jede Funktion macht aus
/// Daten des REST-Clients HTML; was angezeigt wird, folgt den Rechten der Anmeldung, geprüft wird trotzdem immer
/// auf dem Server.
module neko.services.database.presentation.gui.views.pages;

import neko.services.database.presentation.gui.models.api;
import neko.services.database.presentation.gui.views.html;
import std.algorithm : canFind, map;
import std.array : array, join, replace;
import std.conv : to;
import std.format : format;

@safe:

// --- Anmeldung ---

/// Anmeldeseite. Ein Einzelmandanten-Server fragt keinen Mandanten ab; ändert sich die Server-Adresse, lädt htmx
/// das Mandantenfeld passend nach.
string loginView(string server, string tenant, string user, ServerInfo info, string message, string error) {
    auto form = Form("Sign in to hdb", "/login", "Sign in");
    form.raw(format(`<div class="mb-3"><label class="form-label">Server</label><input class="form-control mono" name="server" value="%s" `
            ~ `hx-get="/login/tenant" hx-trigger="change, keyup changed delay:600ms" hx-target="#tenant-field" hx-swap="innerHTML">`
            ~ `<small class="form-hint">For example http://localhost:8080</small></div>`, h(server)));
    form.raw(`<div id="tenant-field">` ~ tenantField(info, tenant) ~ `</div>`);
    form.text("user", "User name", user).password("password", "Password");
    auto content = (message.length ? alert("info", message) : "") ~ (error.length ? alert("danger", error) : "") ~ form.inline();
    return centered("Sign in", content);
}

/// Mandantenfeld der Anmeldung (leer, wenn der Server keinen Mandanten kennt).
string tenantField(ServerInfo info, string tenant) {
    if (!info.tenantLogin)
        return `<p class="form-hint mb-3">This server has a single tenant.</p>`;
    return format(`<div class="mb-3"><label class="form-label">Tenant</label><input class="form-control" name="tenant" value="%s" placeholder="default">`
            ~ `<small class="form-hint">%s</small></div>`, h(tenant), info.mode == "gateway"
            ? "This server forwards each tenant to its database server. Leave the tenant empty for the default tenant."
            : `Leave the tenant empty for the default tenant. System administrators use "system".`);
}

string passwordDialog() {
    return Form("Change password", "/password", "Change password").password("current", "Current password")
        .password("replacement", "New password", "At least 12 characters.").password("confirm", "Repeat new password")
        .note("This signs you out everywhere; sign in again with the new password.").dialog();
}

// --- Tabellen ---

/// Tabellen links, Zeilen der gewählten Tabelle rechts mit WHERE-Filter und Seiten.
PageView tablesView(string[] tables, string table, string where, Grid page, long offset, long pageSize) {
    auto list = `<div class="list-group list-group-flush table-list">`;
    foreach (t; tables)
        list ~= format(`<a class="list-group-item list-group-item-action%s" href="/tables/%s">%s%s</a>`,
            t == table ? " active" : "", seg(t), icon("table"), ` ` ~ h(t));
    list ~= `</div>`;
    if (tables.length == 0)
        list = empty("No tables you can see");

    string right;
    if (table.length == 0)
        right = card("", empty(tables.length ? "Select a table" : "No tables",
                "Rows are shown in pages of " ~ pageSize.to!string ~ "."));
    else {
        auto filter = format(`<form method="get" action="/tables/%s" class="d-flex gap-2 w-100">`
                ~ `<input class="form-control mono" name="where" value="%s" placeholder="WHERE condition, e.g. amount &gt;= 10 AND name LIKE 'A%%'">`
                ~ `<button class="btn">%sFilter</button></form>`, seg(table), h(where), icon("filter"));
        string status = page.rows.length
            ? format("Rows %s to %s of %s", offset + 1, offset + page.rows.length, page.total) : "No rows found";
        auto pager = format(`<div class="card-footer d-flex align-items-center"><p class="m-0 text-secondary">%s</p>`
                ~ `<ul class="pagination m-0 ms-auto">%s%s</ul></div>`, status,
                pageLink(table, where, offset - pageSize, offset > 0, "chevron-left", "Previous"),
                pageLink(table, where, offset + pageSize, offset + pageSize < page.total, "chevron-right", "Next"));
        right = `<div class="card mb-3"><div class="card-header">` ~ filter ~ `</div>`
            ~ dataTable(page, null, "No rows found") ~ pager ~ `</div>`;
    }
    auto content = `<div class="row g-3"><div class="col-12 col-md-3">` ~ card("Tables", list, "", true)
        ~ `</div><div class="col-12 col-md-9">` ~ right ~ `</div></div>`;
    return PageView(table.length ? table : "Tables", "Data", linkButton("/sql", "SQL console", "terminal-2"), content);
}

private string pageLink(string table, string where, long offset, bool enabled, string iconName, string label) {
    auto href = "/tables/" ~ seg(table) ~ queryString(["where", where], ["offset", offset > 0 ? offset.to!string : ""]);
    return format(`<li class="page-item%s"><a class="page-link" href="%s" aria-label="%s">%s</a></li>`,
        enabled ? "" : " disabled", enabled ? h(href) : "#", label, icon(iconName));
}

// --- SQL-Konsole ---

/// Eingabe oben, Ergebnis darunter. Strg+Enter oder der Knopf schickt die Anweisung per htmx; nur das Ergebnis
/// wird ersetzt.
PageView consoleView(string statement, bool transactionOpen) {
    auto content = `<div class="card mb-3"><form hx-post="/sql" hx-target="#sql-result" hx-swap="innerHTML" `
        ~ `hx-trigger="submit, keydown[ctrlKey&&key=='Enter'] from:#statement">`
        ~ `<div class="card-body"><textarea id="statement" name="statement" class="form-control sql-input" rows="6" `
        ~ `spellcheck="false" autofocus>` ~ h(statement) ~ `</textarea></div>`
        ~ `<div class="card-footer d-flex align-items-center gap-3"><button class="btn btn-primary">` ~ icon("player-play")
        ~ `Run</button><span class="text-secondary">Ctrl+Enter runs the statements. Separate several with ";".</span></div>`
        ~ `</form></div><div id="sql-result">` ~ (transactionOpen ? transactionNotice() : "") ~ `</div>`;
    return PageView("SQL console", "Data", "", content);
}

private string transactionNotice() {
    return `<div class="alert alert-warning" role="status"><div class="alert-icon">` ~ icon("lock") ~ `</div><div>`
        ~ `A transaction is open. It holds until COMMIT or ROLLBACK.</div></div>`;
}

/// Ergebnis einer Ausführung (htmx-Fragment).
/// Eine ausgeführte Anweisung: Ergebnis oder Fehler.
struct ConsoleItem {
    string statement;
    SqlOutcome result;
    string error;
}

/// Ergebnisse einer Ausführung (htmx-Fragment), eine Karte je Anweisung; nach einem Fehler folgt keine mehr.
string consoleResults(ConsoleItem[] items, bool transactionOpen) {
    auto r = transactionOpen ? transactionNotice() : "";
    foreach (item; items) {
        auto title = `<span class="mono">` ~ h(item.statement.length > 120 ? item.statement[0 .. 117] ~ "…" : item.statement)
            ~ `</span>`;
        if (item.error.length) {
            r ~= `<div class="card mb-3 border-danger"><div class="card-header"><h3 class="card-title text-truncate">` ~ title
                ~ `</h3></div><div class="card-body text-danger text-break">` ~ h(item.error) ~ `</div></div>`;
            continue;
        }
        auto res = item.result;
        auto text = res.message.length ? res.message : res.grid.columns.length
            ? format("%s row(s)", res.grid.rows.length) : format("%s row(s) affected", res.affected);
        auto body = res.grid.columns.length ? dataTable(res.grid, null, "No rows") : `<div class="card-body">` ~ h(text) ~ `</div>`;
        r ~= `<div class="card mb-3"><div class="card-header"><h3 class="card-title text-truncate">` ~ title ~ `</h3>`
            ~ (res.grid.columns.length ? `<div class="card-actions text-secondary">` ~ h(text) ~ `</div>` : "") ~ `</div>`
            ~ body ~ `</div>`;
    }
    return r;
}

// --- Statistik ---

PageView statsView(TableStat[] stats) {
    Grid g;
    g.columns = ["Table", "Storage", "Live rows", "Deleted rows", "Columns"];
    foreach (t; stats)
        g.rows ~= [t.table, t.storage, t.rows.to!string, t.deletedRows.to!string, t.columns.to!string];
    return PageView("Statistics", "Data", "", card("", dataTable(g, null, "No tables you can see"), "", true));
}

// --- Benutzer ---

/// Benutzer des eigenen Bereichs (Recht manageAccess).
PageView usersView(UserRow[] users) {
    Grid g;
    g.columns = ["User", "Role", "Status", "Additional roles"];
    foreach (u; users)
        g.rows ~= [u.name, u.role.length ? u.role : "(none)", u.active ? "Active" : "Disabled", u.grants.to!string];
    auto table = dataTable(g, (i) {
        auto u = users[i];
        auto base = "/users/" ~ seg(u.name);
        return dialogButton(base ~ "/edit", "Edit", "pencil", "btn-sm btn-ghost-secondary")
            ~ postButton(base ~ "/toggle", u.active ? "Disable" : "Enable", u.active ? "player-stop" : "player-play",
                "btn-sm btn-ghost-secondary", "", [["role", u.role], ["active", u.active ? "" : "on"]])
            ~ dialogButton(base ~ "/password", "Password", "key", "btn-sm btn-ghost-secondary")
            ~ postButton(base ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger", "Delete user " ~ u.name ~ "?");
    }, "No users", (i, j) => j == 2 ? badge(g.rows[i][j], users[i].active ? "green" : "secondary") : null);
    return PageView("Users", "Access", dialogButton("/users/new", "New user", "plus", "btn-primary"), card("", table, "", true));
}

/// Rollen zur Auswahl; außerhalb von system gibt es auch „keine Rolle“ (leerer Wert).
private string[][2] roleOptions(string[] roles, bool system) {
    string[][2] r;
    r[0] = roles.dup;
    r[1] = roles.dup;
    if (!system) {
        r[0] ~= "";
        r[1] ~= "(none)";
    }
    return r;
}

string newUserDialog(string[] roles, bool system) {
    auto o = roleOptions(roles, system);
    return Form("New user", "/users", "Create").text("name", "User name").choice("role", "Role", o[0], "viewer", o[1])
        .password("password", "Password", "At least 12 characters.").password("confirm", "Repeat password").dialog();
}

string editUserDialog(string name, string role, bool active, string[] roles, bool system) {
    auto o = roleOptions(roles, system);
    return Form("User " ~ name, "/users/" ~ seg(name), "Save").choice("role", "Role", o[0], role, o[1])
        .flag("active", "Active", active).dialog();
}

string resetPasswordDialog(string name) {
    return Form("Reset password of " ~ name, "/users/" ~ seg(name) ~ "/password", "Reset")
        .password("password", "New password", "At least 12 characters.").password("confirm", "Repeat password")
        .note("This signs the user out everywhere.").dialog();
}

// --- Sicherungen ---

PageView backupsView(BackupRow[] backups) {
    Grid g;
    g.columns = ["Name", "Label", "Created (UTC)", "Type", "Tables", "Rows", "Size"];
    foreach (b; backups)
        g.rows ~= [b.name, b.label, b.created, b.readable ? b.kind : "unreadable", b.tables.to!string,
            b.rows.to!string, humanSize(b.size)];
    auto table = dataTable(g, (i) {
        auto b = backups[i];
        auto base = "/backups/" ~ seg(b.name);
        return postButton(base ~ "/restore", "Restore", "restore", "btn-sm btn-ghost-secondary", "Replace ALL tables with backup "
            ~ b.name ~ "? Changes made since then are lost. The current state is saved first as a safety backup.")
            ~ postButton(base ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger", "Delete backup " ~ b.name ~ " permanently?");
    }, "No backups yet", (i, j) => j == 3 && !backups[i].readable ? badge("unreadable", "red") : null);
    auto actions = dialogButton("/backups/retention", "Retention", "clock-hour-4")
        ~ dialogButton("/backups/new", "Create backup", "plus", "btn-primary");
    return PageView("Backups", "Data", actions, card("", table, "", true));
}

string createBackupDialog() {
    return Form("Create backup", "/backups", "Create").text("label", "Label (optional)").dialog();
}

string retentionDialog(long days) {
    return Form("Backup retention", "/backups/retention", "Save")
        .number("days", "Keep scheduled and safety backups for (days)", days.to!string, 0, 215)
        .note("Older automatic backups are deleted; the newest scheduled backup always stays. 0 keeps them by count only.")
        .dialog();
}

// --- Mandanten ---

PageView tenantsView(TenantRow[] tenants, bool canManage) {
    Grid g;
    g.columns = ["Tenant", "Label", "Status", "Users", "Allowed networks"];
    foreach (t; tenants)
        g.rows ~= [t.name, t.label, t.active ? "Active" : "Disabled", t.users.to!string,
            t.networks.length ? t.networks.join(", ") : "All"];
    string delegate(size_t) @safe actions = null;
    if (canManage)
        actions = (i) {
            auto t = tenants[i];
            auto base = "/tenants/" ~ seg(t.name);
            return dialogButton(base ~ "/edit", "Edit", "pencil", "btn-sm btn-ghost-secondary")
                ~ postButton(base ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger", "Delete tenant " ~ t.name
                    ~ " with all its users, tables and backups? This can't be undone.");
        };
    auto table = dataTable(g, actions, "No tenants", (i, j) => j == 2 ? badge(g.rows[i][j], tenants[i].active ? "green" : "secondary") : null);
    auto hint = `<p class="text-secondary">Each tenant has its own tables, users and backups. You manage tenants here, `
        ~ `but you can't see their data. Disable a tenant before you delete it.</p>`;
    return PageView("Tenants", "System", canManage ? dialogButton("/tenants/new", "New tenant", "plus", "btn-primary") : "",
        card("", table, "", true) ~ hint);
}

string newTenantDialog() {
    return Form("New tenant", "/tenants", "Create").text("name", "Tenant name").text("label", "Label (optional)")
        .text("admin", "First admin", "admin").password("password", "Password").password("confirm", "Repeat password")
        .note("Lowercase letters, digits, '_' and '-'. Users type the tenant name when they sign in.").dialog();
}

string editTenantDialog(TenantRow t) {
    return Form("Tenant " ~ t.name, "/tenants/" ~ seg(t.name), "Save").text("label", "Label", t.label)
        .flag("active", "Active", t.active).note("Disabling signs out all users of the tenant at once.").dialog();
}

// --- Protokolle ---

/// Suche und Blättern in einem Protokoll. `previous` sind die before-Werte der neueren Seiten (für „Newer“).
PageView logView(LogInfo info, LogFilter f, LogRows found, long[] previous, bool withTenant, long pageSize) {
    auto base = "/logs/" ~ seg(info.kind);
    auto filter = `<form method="get" action="` ~ base ~ `" class="row g-2 align-items-end w-100">`;
    filter ~= `<div class="col-auto">` ~ select("severity", ["", "info", "warning", "error"],
        ["All severities", "info", "warning", "error"], f.severity) ~ `</div>`;
    if (info.available.length)
        filter ~= `<div class="col-auto">` ~ select("category", [""] ~ info.available, ["All categories"] ~ info.available,
            f.category) ~ `</div>`;
    filter ~= `<div class="col"><input class="form-control" name="text" value="` ~ h(f.text) ~ `" placeholder="Search text"></div>`;
    if (info.kind == "audit")
        filter ~= `<div class="col-auto"><input class="form-control" name="actor" value="` ~ h(f.actor) ~ `" placeholder="User"></div>`;
    if (withTenant)
        filter ~= `<div class="col-auto"><input class="form-control" name="tenant" value="` ~ h(f.tenant) ~ `" placeholder="Tenant"></div>`;
    filter ~= `<div class="col-auto"><button class="btn">` ~ icon("search") ~ `Search</button></div></form>`;

    Grid g;
    string[] middle = withTenant ? ["Tenant"] : [];
    if (info.kind == "audit") {
        g.columns = ["Time (UTC)"] ~ middle ~ ["Severity", "Category", "User", "Address", "Action", "Target", "Result", "Message"];
        foreach (r; found.rows)
            g.rows ~= [shortTime(r.time)] ~ (withTenant ? [r.scope_] : []) ~ [r.severity, r.category, r.actor, r.address,
                r.action, r.target, r.success ? "ok" : "failed", oneLine(r.message)];
    } else if (info.kind == "event") {
        g.columns = ["Time (UTC)"] ~ middle ~ ["Severity", "Category", "Message"];
        foreach (r; found.rows)
            g.rows ~= [shortTime(r.time)] ~ (withTenant ? [r.scope_] : []) ~ [r.severity, r.category, oneLine(r.message)];
    } else {
        g.columns = ["Time (UTC)", "Severity", "Source", "Message"];
        foreach (r; found.rows)
            g.rows ~= [shortTime(r.time), r.severity, r.category, oneLine(r.message)];
    }
    immutable severityCol = cast(size_t)(1 + middle.length);
    auto rows = found.rows;
    auto table = dataTable(g, (i) => dialogButton(base ~ "/entry/" ~ rows[i].id.to!string, "", "eye",
            "btn-sm btn-icon btn-ghost-secondary"), previous.length ? "No older entries" : "No entries",
        (i, j) => info.kind != "application" && j == severityCol ? severityBadge(g.rows[i][j])
            : info.kind == "audit" && j == g.columns.length - 2 ? badge(g.rows[i][j], rows[i].success ? "green" : "red") : null);

    // Blättern: die Filter bleiben in der Adresse, `prev` merkt sich den Weg zurück
    string[2][] filters = [["severity", f.severity], ["category", f.category], ["text", f.text], ["actor", f.actor],
        ["tenant", f.tenant]];
    immutable first = previous.length * pageSize;
    string newer = "#", older = "#";
    if (previous.length) {
        string[2][] paging = [["before", previous[$ - 1] > 0 ? previous[$ - 1].to!string : ""],
            ["prev", previous[0 .. $ - 1].map!(p => p.to!string).join(",")]];
        newer = base ~ queryString(filters ~ paging);
    }
    immutable hasOlder = rows.length == pageSize && first + rows.length < found.total;
    if (hasOlder) {
        string[2][] paging = [["before", rows[$ - 1].id.to!string],
            ["prev", (previous ~ f.before).map!(p => p.to!string).join(",")]];
        older = base ~ queryString(filters ~ paging);
    }
    auto status = rows.length ? format("Entries %s–%s of %s", first + 1, first + rows.length, found.total)
        : (previous.length ? "No older entries" : "No entries");
    auto pager = format(`<div class="card-footer d-flex align-items-center"><p class="m-0 text-secondary">%s</p>`
            ~ `<ul class="pagination m-0 ms-auto"><li class="page-item%s"><a class="page-link" href="%s">%s Newer</a></li>`
            ~ `<li class="page-item%s"><a class="page-link" href="%s">Older %s</a></li></ul></div>`, status,
            previous.length ? "" : " disabled", h(newer), icon("chevron-left"), hasOlder ? "" : " disabled", h(older),
            icon("chevron-right"));
    auto content = `<div class="card mb-3"><div class="card-header">` ~ filter ~ `</div>` ~ table ~ pager ~ `</div>`;
    return PageView(info.title, "Logs", info.editable ? dialogButton(base ~ "/settings", "Settings", "settings") : "", content);
}

private string select(string name, const string[] values, const string[] labels, string selected) {
    auto r = `<select class="form-select" name="` ~ h(name) ~ `">`;
    foreach (i, v; values)
        r ~= `<option value="` ~ h(v) ~ `"` ~ (v == selected ? " selected" : "") ~ `>` ~ h(labels[i]) ~ `</option>`;
    return r ~ `</select>`;
}

private string severityBadge(string severity) {
    auto color = severity == "error" ? "red" : severity == "warning" ? "yellow" : severity == "debug" ? "secondary" : "azure";
    return badge(severity, color);
}

/// Der ganze Eintrag als Dialog.
string logEntryDialog(LogInfo info, LogRow r) {
    string[2][] lines = [["Time", r.time], ["Severity", r.severity], ["Tenant", r.scope_],
        [info.kind == "application" ? "Source" : "Category", r.category]];
    if (info.kind == "audit")
        lines ~= [["User", r.actor], ["Address", r.address], ["Action", r.action], ["Target", r.target],
            ["Result", r.success ? "ok" : "failed"]];
    auto body = `<dl class="row">`;
    foreach (l; lines)
        if (l[1].length)
            body ~= `<dt class="col-3">` ~ h(l[0]) ~ `</dt><dd class="col-9 text-break">` ~ h(l[1]) ~ `</dd>`;
    body ~= `</dl>` ~ (r.message.length ? pre(r.message) : "");
    return infoDialog(info.title ~ " · entry " ~ r.id.to!string, body);
}

string logSettingsDialog(LogInfo info) {
    auto s = info.settings;
    auto form = Form(info.title ~ " settings", "/logs/" ~ seg(info.kind) ~ "/settings", "Save");
    form.flag("enabled", "Record entries", s.enabled)
        .choice("minSeverity", "Minimum severity", ["debug", "info", "warning", "error"], s.minSeverity)
        .number("retentionDays", "Keep for (days)", s.retentionDays.to!string, 1)
        .number("maxEntries", "Keep at most (entries)", s.maxEntries.to!string, 1);
    if (info.available.length) {
        form.raw(`<div class="form-label">Recorded categories</div>`);
        foreach (c; info.available) {
            immutable mandatory = info.mandatory.canFind(c);
            form.flag("categories", categoryLabel(info.kind, c) ~ (mandatory ? " (always recorded)" : ""),
                s.categories.canFind(c), mandatory, c);
        }
    }
    if (info.kind == "audit")
        form.note("Changes to these settings are always recorded in the audit log, even when recording is off.");
    return form.dialog();
}

/// Erklärung einer Kategorie für die Einstellungen.
private string categoryLabel(string kind, string category) {
    static immutable string[string] audit = [
        "auth": "auth: sign-in, sign-out, failed sign-ins, own password",
        "users": "users: users, password resets, grants",
        "roles": "roles: custom roles",
        "network": "network: allowed networks",
        "tenants": "tenants: tenant management",
        "backups": "backups: create, download, upload, restore, delete, schedule",
        "replication": "replication: replica setup, full snapshots",
        "schema": "schema: CREATE and DROP TABLE",
        "data": "data: INSERT, UPDATE, DELETE (table and row count only)",
        "maintenance": "maintenance: checkpoint, delta merge",
        "logs": "logs: changes to log settings",
    ];
    static immutable string[string] event = [
        "server": "server: start, stop, first-time setup",
        "backups": "backups: scheduled backups",
        "replication": "replication: state changes and errors",
    ];
    auto table = kind == "audit" ? audit : event;
    if (auto label = category in table)
        return *label;
    return category;
}

private string oneLine(string text) {
    return text.replace("\r", " ").replace("\n", " ");
}

unittest {
    Grid g;
    g.columns = ["id"];
    g.rows = [["1"], ["2"]];
    g.total = 250;
    auto v = tablesView(["orders", "a b"], "a b", "x > 1", g, 100, 100);
    assert(v.title == "a b" && v.content.canFind(`href="/tables/a%20b"`) && v.content.canFind("Rows 101 to 102 of 250"));
    assert(v.content.canFind(`href="/tables/a%20b?where=x%20%3E%201"`)); // zurück zur ersten Seite
    assert(v.content.canFind(`value="x &gt; 1"`));

    auto info = LogInfo("audit", LogSettingsData.init, ["auth", "logs"], ["logs"], true);
    LogFilter f;
    f.text = "fail";
    f.before = 9;
    LogRow[] rows;
    foreach (id; [8L, 7L])
        rows ~= LogRow(id, "2026-11-08T10:00:00.000Z", "warning", "acme", "auth", "eve", "", "login", "", "<x>", false);
    auto page = logView(info, f, LogRows(rows, 10), [0L, 20], true, 2);
    assert(page.content.canFind("Entries 5–6 of 10") && page.content.canFind("&lt;x&gt;"));
    assert(page.content.canFind(`href="/logs/audit?text=fail&amp;before=7&amp;prev=0%2C20%2C9"`), page.content);
    assert(page.content.canFind(`href="/logs/audit?text=fail&amp;before=20&amp;prev=0"`));
    assert(logSettingsDialog(info).canFind(`<input type="hidden" name="categories" value="logs">`));

    SqlOutcome o;
    o.affected = 3;
    auto results = consoleResults([ConsoleItem("DELETE FROM t", o), ConsoleItem("SELECT <x>", SqlOutcome.init, "boom")], true);
    assert(results.canFind("3 row(s) affected") && results.canFind("transaction is open"));
    assert(results.canFind("SELECT &lt;x&gt;") && results.canFind("boom"));
    assert(newUserDialog(["admin"], false).canFind(`<option value="">(none)</option>`));
    assert(!newUserDialog(["admin"], true).canFind("(none)"));
}
