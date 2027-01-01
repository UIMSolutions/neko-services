/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Seiten des Admin-Clients für die Cloud-Funktionen: Instanzen (Bereich system), Überwachung, Advisor, Workloads,
/// Calculation Views, Bindungen, Datenprodukte und Assistent. Die Daten sind die JSON-Antworten der REST-API.
module neko.services.database.presentation.gui.views.cloud;

import neko.services.database.presentation.gui.models.api;
import neko.services.database.presentation.gui.views.html;
import std.array : join;
import std.conv : to;
import std.format : format;
import std.json : JSONType, JSONValue;

@safe:

/// Feld eines JSON-Objekts als Text; fehlt es, leer.
string field(JSONValue item, string key) {
    if (item.type != JSONType.object)
        return "";
    if (auto v = key in item.objectNoRef)
        return v.type == JSONType.null_ ? "" : cellText(*v);
    return "";
}

private bool flagOf(JSONValue item, string key) {
    return field(item, key) == "true";
}

private JSONValue[] items(JSONValue list) @trusted {
    return list.type == JSONType.array ? list.arrayNoRef : null;
}

private double num(JSONValue v) {
    return v.type == JSONType.float_ ? v.floating : v.type == JSONType.integer ? cast(double) v.integer
        : v.type == JSONType.uinteger ? cast(double) v.uinteger : 0;
}

private string statusBadge(string status) {
    auto color = status == "running" || status == "true" || status == "active" ? "green"
        : status == "stopped" || status == "false" ? "secondary" : status == "error" || status == "failed" ? "red" : "azure";
    return badge(status, color);
}

private string severityBadge(string severity) {
    auto color = severity == "high" || severity == "critical" || severity == "error" ? "red"
        : severity == "medium" || severity == "warning" ? "yellow" : "azure";
    return badge(severity, color);
}

// --- Instanzen (Bereich system) ---

private immutable string[] classes = ["memory", "compute", "highMemory"];

PageView instancesView(JSONValue list, bool canManage, bool canMonitor) {
    static immutable keys = ["name", "status", "performanceClass", "memoryGb", "vcpus", "storageGb", "nseEnabled",
        "ecnNodes", "users", "region", "createdAt"];
    auto g = jsonGrid(list, keys.dup, ["Name", "Status", "Class", "Memory GB", "vCPUs", "Storage GB", "NSE", "ECN",
            "Users", "Region", "Created (UTC)"]);
    auto all = items(list);
    string delegate(size_t) @safe actions = null;
    if (canManage || canMonitor)
        actions = (i) {
            auto name = field(all[i], "name");
            auto base = "/instances/" ~ seg(name);
            string r;
            if (canMonitor)
                r ~= dialogButton(base ~ "/advisors", "Advisors", "bulb", "btn-sm btn-ghost-secondary");
            if (canManage) {
                r ~= dialogButton(base ~ "/resize", "Resize", "arrows-maximize", "btn-sm btn-ghost-secondary");
                r ~= field(all[i], "status") == "stopped"
                    ? postButton(base ~ "/start", "Start", "player-play", "btn-sm btn-ghost-secondary")
                    : postButton(base ~ "/stop", "Stop", "player-stop", "btn-sm btn-ghost-secondary", "Stop instance " ~ name ~ "?");
                r ~= postButton(base ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger", "Delete instance " ~ name
                    ~ " with all data, users and backups permanently? This can't be undone.");
            }
            return r;
        };
    auto table = dataTable(g, actions, "No instances yet", (i, j) => j == 1 ? statusBadge(g.rows[i][j])
            : j == 10 ? `<span class="text-nowrap">` ~ h(shortTime(g.rows[i][j])) ~ `</span>` : null);
    return PageView("Instances", "System", canManage ? dialogButton("/instances/new", "New instance", "plus", "btn-primary") : "",
        card("", table, "", true));
}

string newInstanceDialog() {
    return Form("Create instance", "/instances", "Create").text("name", "Name").text("description", "Description")
        .number("memory", "Memory (GB, multiple of 16)", "32", 16).text("storage", "Storage (GB)", "", "Empty: 4 × memory.")
        .choice("class", "Performance class", classes, "memory").flag("nse", "Native Storage Extension", false)
        .number("ecn", "Elastic compute nodes", "0").text("admin", "Administrator", "admin")
        .password("password", "Administrator password").dialog();
}

string resizeDialog(JSONValue inst) {
    auto name = field(inst, "name");
    return Form("Resize " ~ name, "/instances/" ~ seg(name) ~ "/resize", "Apply")
        .number("memory", "Memory (GB)", field(inst, "memoryGb"), 16).number("storage", "Storage (GB)", field(inst, "storageGb"), 1)
        .choice("class", "Performance class", classes, field(inst, "performanceClass"))
        .flag("nse", "Native Storage Extension", flagOf(inst, "nseEnabled"))
        .number("ecn", "Elastic compute nodes", field(inst, "ecnNodes")).dialog();
}

string recommendationsDialog(string title, JSONValue list) {
    string body;
    foreach (x; items(list))
        body ~= `<div class="mb-3"><div class="d-flex gap-2 align-items-center">` ~ severityBadge(field(x, "severity"))
            ~ `<strong>` ~ h(field(x, "title")) ~ `</strong></div><div class="text-secondary">` ~ h(field(x, "detail"))
            ~ `</div></div>`;
    return infoDialog(title, body.length ? body : empty("No recommendations yet", "The instance needs metrics first."));
}

// --- Überwachung ---

PageView monitoringView(JSONValue o, JSONValue traces, bool canManage) {
    auto c = o["current"];
    string tile(string label, string value, string sub = "") {
        return `<div class="col-6 col-lg-3"><div class="card card-sm"><div class="card-body"><div class="subheader">` ~ h(label)
            ~ `</div><div class="h1 mb-0">` ~ h(value) ~ `</div>` ~ (sub.length ? `<div class="text-secondary small">` ~ h(sub) ~ `</div>` : "")
            ~ `</div></div></div>`;
    }

    auto tiles = `<div class="row row-cards mb-3">`
        ~ tile("Statements", field(o, "statements"), "since start")
        ~ tile("Errors", field(o, "errors"), field(o, "expensive") ~ " expensive")
        ~ tile("Workload violations", field(o, "violations"))
        ~ tile("Current interval", field(c, "statements") ~ " stmts", format("avg %.1f ms · %s samples · %s cores", num(c["avgMs"]),
                items(o["samples"]).length, field(o, "workers")))
        ~ `</div>`;
    auto g = jsonGrid(traces, ["time", "kind", "user", "durationMs", "rows", "workloadClass", "statement", "error"],
        ["Time (UTC)", "Kind", "User", "ms", "Rows", "Workload", "Statement", "Error"]);
    auto table = dataTable(g, null, "No trace entries", (i, j) => j == 0 ? `<span class="text-nowrap">` ~ h(shortTime(g.rows[i][j])) ~ `</span>`
            : j == 6 ? `<span class="mono cell d-inline-block" title="` ~ h(g.rows[i][j]) ~ `">` ~ h(g.rows[i][j]) ~ `</span>` : null);
    auto actions = dialogButton("/monitoring/issues", "Issue summary", "list-details");
    if (canManage)
        actions ~= dialogButton("/monitoring/trace", "Trace settings", "settings")
            ~ postButton("/monitoring/clear", "Clear trace", "trash", "btn-ghost-danger", "Delete all trace entries?");
    return PageView("Monitoring", "Operations", actions, tiles ~ card("Trace", table, "", true));
}

string traceSettingsDialog(JSONValue s) {
    return Form("Trace settings", "/monitoring/trace", "Save").flag("sql", "Trace all statements (SQL trace)", flagOf(s, "sqlTrace"))
        .flag("errors", "Trace failed statements", flagOf(s, "traceErrors"))
        .number("expensive", "Expensive statement threshold (ms)", field(s, "expensiveThresholdMs"), 0, long.max, "0 turns it off.")
        .number("max", "Entries kept", field(s, "maxEntries"), 1).dialog();
}

// --- Advisor ---

PageView advisorsView(JSONValue list) {
    auto g = jsonGrid(list, ["advisor", "severity", "target", "title", "action", "detail"],
        ["Advisor", "Severity", "Target", "Recommendation", "Action", "Details"]);
    auto table = dataTable(g, null, "No recommendations", (i, j) => j == 1 ? severityBadge(g.rows[i][j])
            : j >= 3 ? `<div class="cell-wrap">` ~ h(g.rows[i][j]) ~ `</div>` : null);
    return PageView("Advisors", "Operations", postButton("/advisors/run", "Run all advisors", "sparkles", "btn-primary"),
        card("", table, "", true));
}

// --- Workloads ---

PageView workloadsView(JSONValue classesList, JSONValue mappings, bool canManage) {
    auto all = items(classesList);
    auto g = jsonGrid(classesList, ["name", "priority", "statementTimeoutSeconds", "statementMemoryLimitMb",
            "totalStatementLimit", "statementThreadLimit", "enabled"], ["Name", "Priority", "Timeout s", "Memory MB",
            "Statements", "Threads", "Enabled"]);
    string delegate(size_t) @safe classActions = null;
    if (canManage)
        classActions = (i) {
            auto name = field(all[i], "name");
            return dialogButton("/workloads/class" ~ queryString(["name", name]), "Edit", "pencil", "btn-sm btn-ghost-secondary")
                ~ postButton("/workloads/classes/" ~ seg(name) ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger",
                    "Delete workload class " ~ name ~ "?");
        };
    auto classTable = dataTable(g, classActions, "No workload classes", (i, j) => j == 6 ? statusBadge(g.rows[i][j]) : null);

    auto maps = items(mappings);
    Grid m;
    m.columns = ["Mapping", "Workload class", "Applies to"];
    foreach (x; maps)
        m.rows ~= [field(x, "name"), field(x, "workloadClass"), field(x, "userName").length ? "user " ~ field(x, "userName")
            : "role " ~ field(x, "roleName")];
    string delegate(size_t) @safe mapActions = null;
    if (canManage)
        mapActions = (i) => postButton("/workloads/mappings/" ~ seg(m.rows[i][0]) ~ "/delete", "Delete", "trash",
            "btn-sm btn-ghost-danger", "Delete mapping " ~ m.rows[i][0] ~ "?");
    auto mapTable = dataTable(m, mapActions, "No mappings yet");

    auto actions = canManage ? dialogButton("/workloads/mapping", "Map user or role", "users")
        ~ dialogButton("/workloads/class", "New class", "plus", "btn-primary") : "";
    return PageView("Workloads", "Operations", actions, card("Workload classes", classTable, "", true)
        ~ card("Mappings", mapTable, "", true)
        ~ `<p class="text-secondary">A user mapping wins over a role mapping; with several matches the highest priority wins.</p>`);
}

/// Neue oder bestehende Klasse (`cls` ist dann ihr JSON-Objekt).
string workloadClassDialog(JSONValue cls) {
    immutable existing = cls.type == JSONType.object;
    string v(string key, string fallback) {
        return existing ? field(cls, key) : fallback;
    }

    auto f = Form(existing ? "Workload class " ~ field(cls, "name") : "New workload class", "/workloads/class", "Save");
    if (existing)
        f.hidden("name", field(cls, "name"));
    else
        f.text("name", "Name");
    return f.number("priority", "Priority (0-9)", v("priority", "5"), 0, 9)
        .number("timeout", "Statement timeout (s, 0: none)", v("statementTimeoutSeconds", "0"))
        .number("memory", "Statement memory limit (MB, 0: none)", v("statementMemoryLimitMb", "0"))
        .number("limit", "Total statement limit (0: none)", v("totalStatementLimit", "0"))
        .number("threads", "Statement thread limit (0: none)", v("statementThreadLimit", "0"))
        .flag("enabled", "Enabled", existing ? flagOf(cls, "enabled") : true).dialog();
}

string workloadMappingDialog(string[] classNames) {
    return Form("Workload mapping", "/workloads/mapping", "Save").text("name", "Mapping name")
        .choice("class", "Workload class", classNames, classNames.length ? classNames[0] : "")
        .text("user", "User (optional)").text("role", "Role (optional)")
        .note("Give a user or a role. A user mapping wins over a role mapping.").dialog();
}

// --- Calculation Views ---

PageView viewsView(JSONValue list, bool canManage) {
    auto all = items(list);
    auto g = jsonGrid(list, ["name", "viewType", "label", "baseTable", "outputColumns", "filter", "updatedAt"],
        ["Name", "Type", "Label", "Base table", "Output", "Filter", "Changed (UTC)"]);
    auto table = dataTable(g, (i) {
        auto name = field(all[i], "name");
        auto base = "/views/" ~ seg(name);
        auto r = dialogButton(base ~ "/preview", "Preview", "eye", "btn-sm btn-ghost-secondary")
            ~ dialogButton(base ~ "/sql", "SQL", "code", "btn-sm btn-ghost-secondary");
        if (canManage)
            r ~= postButton(base ~ "/delete", "Delete", "trash", "btn-sm btn-ghost-danger", "Delete calculation view " ~ name ~ "?");
        return r;
    }, "No calculation views", (i, j) => j == 6 ? `<span class="text-nowrap">` ~ h(shortTime(g.rows[i][j])) ~ `</span>` : null);
    return PageView("Calculation views", "Modeling", canManage ? dialogButton("/views/new", "New view", "plus", "btn-primary") : "",
        card("", table, "", true));
}

string newViewDialog() {
    return Form("New calculation view", "/views", "Create").text("name", "Name").text("label", "Label")
        .text("base", "Base table").text("attributes", "Attributes", "", "col[:LABEL], comma separated", "region, product:Product")
        .text("measures", "Measures", "", "sum|count|avg|min|max|countDistinct(col)[:LABEL], comma separated", "sum(amount):Revenue")
        .text("filter", "Filter (WHERE condition, optional)")
        .note("Joins and descriptions: create the view via REST or hdb-cli cloud views create FILE.json.").dialog();
}

string viewPreviewDialog(string name, JSONValue data) {
    string[] cols;
    foreach (c; items(data["columns"]))
        cols ~= c.str;
    return infoDialog("Preview of " ~ name, `<div class="card">` ~ dataTable(jsonGrid(data["rows"], cols), null, "No rows") ~ `</div>`,
        "modal-xl");
}

// --- Bindungen ---

PageView bindingsView(JSONValue list, JSONValue credentials = JSONValue.init) {
    auto all = items(list);
    auto g = jsonGrid(list, ["name", "application", "user", "role", "createdAt", "createdBy"],
        ["Name", "Application", "Technical user", "Role", "Created (UTC)", "By"]);
    auto table = dataTable(g, (i) => postButton("/bindings/" ~ seg(field(all[i], "name")) ~ "/delete", "Unbind", "trash",
            "btn-sm btn-ghost-danger", "Unbind " ~ field(all[i], "name") ~ "? Its technical user is deleted."), "No bindings",
        (i, j) => j == 4 ? `<span class="text-nowrap">` ~ h(shortTime(g.rows[i][j])) ~ `</span>` : null);
    string top;
    if (credentials.type != JSONType.null_)
        top = card("Credentials", `<div class="alert alert-warning">Store these credentials now, the password is not shown again.</div>`
                ~ pre(credentials.toPrettyString));
    return PageView("Bindings", "Integration", dialogButton("/bindings/new", "Bind application", "plug", "btn-primary"),
        top ~ card("", table, "", true));
}

string bindDialog() {
    return Form("Bind application", "/bindings", "Bind").text("name", "Binding name").text("application", "Application")
        .text("role", "Role", "editor").dialog();
}

// --- Datenprodukte ---

PageView productsView(JSONValue list, bool canManage) {
    auto all = items(list);
    auto g = jsonGrid(list, ["id", "version", "title", "provider", "rows", "installed", "description"],
        ["Id", "Version", "Title", "Provider", "Rows", "Installed", "Description"]);
    string delegate(size_t) @safe actions = null;
    if (canManage)
        actions = (i) {
            auto id = field(all[i], "id");
            auto base = "/products/" ~ seg(id);
            return flagOf(all[i], "installed")
                ? postButton(base ~ "/uninstall", "Uninstall", "trash", "btn-sm btn-ghost-danger", "Uninstall " ~ id ~ "? Its tables are dropped.")
                : postButton(base ~ "/install", "Install", "package", "btn-sm btn-ghost-primary");
        };
    auto table = dataTable(g, actions, "No data products", (i, j) => j == 5 ? statusBadge(g.rows[i][j])
            : j == 6 ? `<div class="cell-wrap">` ~ h(g.rows[i][j]) ~ `</div>` : null);
    return PageView("Data products", "Integration", "", card("", table, "", true));
}

// --- Assistent ---

/// Verlauf (Frage, Antwort) und Eingabe; die Antwort hängt htmx unten an.
PageView assistantView(string[2][] transcript) {
    string entries;
    foreach (t; transcript)
        entries ~= assistantReply(t[0], t[1]);
    auto content = `<div class="card"><div class="card-body transcript" id="transcript">`
        ~ (entries.length ? entries : `<p class="text-secondary" id="assistant-intro">Ask for status, maintenance, backups, issue summaries, `
            ~ `advisors or a guide. Chain tasks with ";" or "then", e.g. "merge delta; checkpoint; summarize issues".</p>`)
        ~ `</div><div class="card-footer"><form class="d-flex gap-2" hx-post="/assistant" hx-target="#transcript" hx-swap="beforeend" `
        ~ `hx-on::after-request="if(event.detail.successful){this.reset();var i=document.getElementById('assistant-intro');if(i)i.remove()}">`
        ~ `<input class="form-control" name="message" placeholder="status; run advisors" autocomplete="off" autofocus>`
        ~ `<button class="btn btn-primary">` ~ icon("send") ~ `Ask</button></form></div></div>`;
    return PageView("Assistant", "Help", postButton("/assistant/clear", "Clear", "trash", "btn-ghost-secondary"), content);
}

string assistantReply(string message, string answer) {
    return `<div class="mb-3"><div class="d-flex justify-content-end mb-2"><div class="badge bg-primary-lt text-wrap text-start p-2 fs-5">`
        ~ h(message) ~ `</div></div><div class="d-flex gap-2">` ~ icon("message-chatbot") ~ pre(answer) ~ `</div></div>`;
}

unittest {
    import std.algorithm : canFind;
    import std.json : parseJSON;

    auto list = parseJSON(`[{"name":"a b","status":"stopped","memoryGb":32,"nseEnabled":false,"createdAt":"2026-11-08T10:00:00Z"}]`);
    auto v = instancesView(list, true, true);
    assert(v.content.canFind(`/instances/a%20b/start`) && !v.content.canFind(`/instances/a%20b/stop`));
    assert(v.content.canFind("2026-11-08 10:00:00") && v.content.canFind("bg-secondary-lt"));
    assert(resizeDialog(list[0]).canFind(`name="memory" value="32"`));
    assert(field(list[0], "missing") == "" && field(list[0], "nseEnabled") == "false");
    auto cls = parseJSON(`{"name":"etl","priority":3,"enabled":false}`);
    auto d = workloadClassDialog(cls);
    assert(d.canFind(`type="hidden" name="name" value="etl"`) && d.canFind(`value="3"`) && !d.canFind(" checked"));
    assert(assistantReply("<q>", "a").canFind("&lt;q&gt;"));
}
