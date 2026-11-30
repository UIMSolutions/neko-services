/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Bausteine der Oberfläche: Tabler-Markup (https://tabler.io) mit htmx-Attributen. Alles, was von außen kommt,
/// geht durch `h` (HTML-Escaping); die Funktionen hier haben keine eigene Logik und rufen keinen Server.
module neko.services.database.presentation.gui.views.html;

import neko.services.database.presentation.gui.models.api : Grid;
import std.array : appender, join, replace;
import std.conv : to;
import std.format : format;
import std.uri : encodeComponent;

@safe:

/// HTML-Escaping für Text und Attributwerte.
string h(string s) pure {
    auto r = appender!string;
    foreach (char c; s)
        switch (c) {
        case '&':
            r ~= "&amp;";
            break;
        case '<':
            r ~= "&lt;";
            break;
        case '>':
            r ~= "&gt;";
            break;
        case '"':
            r ~= "&quot;";
            break;
        case '\'':
            r ~= "&#39;";
            break;
        default:
            r ~= c;
        }
    return r[];
}

/// Name als Pfadsegment einer URL der Oberfläche.
string seg(string name) {
    return encodeComponent(name);
}

/// Abfrageteil aus Namen und Werten; leere Werte entfallen.
string queryString(string[2][] pairs...) {
    string[] parts;
    foreach (p; pairs)
        if (p[1].length)
            parts ~= encodeComponent(p[0]) ~ "=" ~ encodeComponent(p[1]);
    return parts.length ? "?" ~ parts.join("&") : "";
}

// --- Symbole (Tabler Icons, eingebettet) ---

private immutable string[] iconNames = [
    "activity", "adjustments", "alert-circle", "archive", "arrows-maximize", "building", "bulb", "chart-bar",
    "chart-pie", "chevron-left", "chevron-right", "circle-check", "clock-hour-4", "code", "database", "eye",
    "file-text", "filter", "key", "list-details", "lock", "logout", "message-chatbot", "moon", "package", "pencil",
    "player-play", "player-skip-forward", "player-stop", "plug", "plus", "refresh", "restore", "search", "send",
    "server", "settings", "shield-check", "sparkles", "sun", "table", "terminal-2", "trash", "user", "users", "x",
];

private immutable string[string] iconSvgs;

shared static this() @trusted {
    string[string] map;
    static foreach (name; iconNames)
        map[name] = import("vendor/icons/" ~ name ~ ".svg");
    iconSvgs = cast(immutable) map;
}

/// Ein Tabler-Symbol als Inline-SVG; unbekannte Namen ergeben nichts.
string icon(string name) {
    if (auto svg = name in iconSvgs)
        return *svg;
    return "";
}

// --- Eingebettete Dateien ---

/// Statische Dateien unter /assets/: Name → (Inhaltstyp, Inhalt).
string[2] asset(string name) {
    switch (name) {
    case "tabler.min.css":
        return ["text/css; charset=utf-8", import("vendor/tabler.min.css")];
    case "htmx.min.js":
        return ["text/javascript; charset=utf-8", import("vendor/htmx.min.js")];
    case "app.css":
        return ["text/css; charset=utf-8", appCss];
    case "app.js":
        return ["text/javascript; charset=utf-8", appJs];
    default:
        return ["", ""];
    }
}

private enum appCss = `
.app-busy{position:fixed;top:0;left:0;right:0;z-index:2000;height:3px;border-radius:0;background:transparent}
dialog.app-dialog{padding:0;border:0;background:transparent;max-width:none;max-height:none;color:inherit}
dialog.app-dialog[open]{display:block}
dialog.app-dialog::backdrop{background:rgba(24,36,51,.6)}
dialog.app-dialog .modal-dialog{pointer-events:auto;margin:3rem auto}
dialog.app-dialog .modal-body{max-height:70vh;overflow:auto}
.cell{max-width:28rem;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.cell-wrap{max-width:36rem;white-space:normal;word-break:break-word}
.null{color:var(--tblr-secondary);font-style:italic}
.mono,.sql-input{font-family:var(--tblr-font-monospace)}
pre.app-pre{white-space:pre-wrap;word-break:break-word;margin:0;max-height:60vh;overflow:auto}
.transcript{max-height:60vh;overflow:auto}
.navbar-vertical{overflow-y:auto}
.navbar-vertical .nav-group{padding:1rem 1rem .25rem;font-size:.7rem;text-transform:uppercase;letter-spacing:.04em;color:var(--tblr-gray-500)}
.table-list .list-group-item{padding:.5rem 1rem}
td.actions{white-space:nowrap;text-align:right}
td.actions form{display:inline}
`;

private enum appJs = `
(function () {
  // Dialoge kommen per htmx in #dialog-host und öffnen sich als modales <dialog>
  document.addEventListener('htmx:afterSwap', function (e) {
    var t = e.detail.target;
    if (t && t.id === 'dialog-host') {
      var d = t.querySelector('dialog');
      if (d) { d.showModal(); var f = d.querySelector('[autofocus]'); if (f) f.focus(); }
    }
    var tr = document.getElementById('transcript');
    if (tr) tr.scrollTop = tr.scrollHeight;
  });
  document.addEventListener('close', function (e) {
    if (e.target.tagName === 'DIALOG') e.target.remove();
  }, true);
  document.addEventListener('click', function (e) {
    var c = e.target.closest('[data-close]');
    if (c) { var d = c.closest('dialog'); if (d) d.close(); }
    if (e.target.closest('[data-theme-toggle]')) {
      var root = document.documentElement;
      var next = root.getAttribute('data-bs-theme') === 'dark' ? 'light' : 'dark';
      root.setAttribute('data-bs-theme', next);
      try { localStorage.setItem('hdb-theme', next); } catch (x) {}
    }
  });
})();
`;

private enum themeInit = `<script>(function(){var t;try{t=localStorage.getItem('hdb-theme')}catch(e){}`
    ~ `if(!t)t=matchMedia('(prefers-color-scheme: dark)').matches?'dark':'light';`
    ~ `document.documentElement.setAttribute('data-bs-theme',t)})();</script>`;

// Fehlerseiten (4xx/5xx) ersetzen den Inhalt ebenfalls, 204 tauscht nichts
private enum htmxConfig = `<meta name="htmx-config" content='{"responseHandling":[{"code":"204","swap":false},`
    ~ `{"code":".*","swap":true}],"scrollIntoViewOnBoost":false,"defaultFocusScroll":false}'>`;

private string head(string title) {
    return `<!doctype html><html lang="en"><head><meta charset="utf-8">`
        ~ `<meta name="viewport" content="width=device-width, initial-scale=1"><title>` ~ h(title)
        ~ ` · hdb Admin</title><link rel="icon" href="data:,">` ~ themeInit
        ~ `<link rel="stylesheet" href="/assets/tabler.min.css"><link rel="stylesheet" href="/assets/app.css">`
        ~ `<script src="/assets/htmx.min.js"></script>` ~ htmxConfig
        ~ `<script src="/assets/app.js" defer></script></head>`;
}

private enum busy = `<div id="busy" class="progress htmx-indicator app-busy"><div class="progress-bar progress-bar-indeterminate"></div></div>`;

// --- Rahmen ---

/// Eintrag der Seitenleiste. Ein Eintrag ohne href ist eine Gruppenüberschrift.
struct NavItem {
    string href, label, iconName;
}

/// Was der Rahmen einer Seite zeigt.
struct Shell {
    NavItem[] nav;
    string active; // href des aktiven Eintrags
    string user, tenant, role, server;
    string ok, err; // Meldungen nach einer Aktion
}

/// Inhalt einer Seite: Überschrift, Knöpfe rechts daneben und Körper.
struct PageView {
    string title, pretitle, actions, content;
}

/// Ganze Seite mit Seitenleiste, Kopf und Meldungen.
string layout(const Shell shell, const PageView page) {
    auto r = appender!string;
    r ~= head(page.title);
    r ~= `<body hx-boost="true" hx-indicator="#busy">` ~ busy;
    r ~= `<aside class="navbar navbar-vertical navbar-expand-sm" data-bs-theme="dark"><div class="container-fluid">`;
    r ~= `<a class="navbar-brand navbar-brand-autodark px-3 gap-2" href="/">` ~ icon("database") ~ `hdb Admin</a>`;
    r ~= `<div class="navbar-collapse" id="sidebar-menu"><ul class="navbar-nav pt-sm-2">`;
    foreach (item; shell.nav) {
        if (item.href.length == 0) {
            r ~= `<li class="nav-group">` ~ h(item.label) ~ `</li>`;
            continue;
        }
        r ~= format(`<li class="nav-item%s"><a class="nav-link" href="%s"><span class="nav-link-icon">%s</span>`
                ~ `<span class="nav-link-title">%s</span></a></li>`, item.href == shell.active ? " active" : "",
                h(item.href), icon(item.iconName), h(item.label));
    }
    r ~= `</ul></div></div></aside>`;
    r ~= `<div class="page"><div class="page-wrapper"><div class="page-header d-print-none"><div class="container-xl">`;
    r ~= `<div class="row g-2 align-items-center"><div class="col">`;
    if (page.pretitle.length)
        r ~= `<div class="page-pretitle">` ~ h(page.pretitle) ~ `</div>`;
    r ~= `<h2 class="page-title">` ~ h(page.title) ~ `</h2></div>`;
    r ~= `<div class="col-auto ms-auto d-flex flex-wrap gap-2 align-items-center">` ~ page.actions;
    r ~= `<a class="btn btn-icon" href="" title="Refresh" aria-label="Refresh">` ~ icon("refresh") ~ `</a>`;
    r ~= `<button type="button" class="btn btn-icon" data-theme-toggle title="Light or dark theme" aria-label="Toggle theme">`
        ~ icon("sun") ~ `</button>`;
    r ~= `</div></div></div></div>`;
    r ~= `<div class="page-body"><div class="container-xl">`;
    if (shell.ok.length)
        r ~= alert("success", shell.ok);
    if (shell.err.length)
        r ~= alert("danger", shell.err);
    r ~= page.content;
    r ~= `</div></div>`;
    r ~= `<footer class="footer footer-transparent d-print-none"><div class="container-xl d-flex flex-wrap gap-3 align-items-center text-secondary">`;
    r ~= `<span>` ~ icon("user") ~ ` ` ~ h(shell.user) ~ (shell.role.length ? ` · ` ~ h(shell.role) : "") ~ `</span>`;
    r ~= `<span>` ~ icon("building") ~ ` ` ~ h(shell.tenant) ~ `</span>`;
    r ~= `<span class="mono">` ~ icon("server") ~ ` ` ~ h(shell.server) ~ `</span>`;
    r ~= `<span class="ms-auto d-flex gap-2">`;
    r ~= dialogButton("/password", "Change password", "key", "btn-sm");
    r ~= `<form method="post" action="/logout"><button class="btn btn-sm">` ~ icon("logout") ~ `Sign out</button></form>`;
    r ~= `</span></div></footer>`;
    r ~= `</div></div><div id="dialog-host"></div></body></html>`;
    return r[];
}

/// Seite ohne Seitenleiste (Anmeldung).
string centered(string title, string content) {
    return head(title) ~ `<body hx-boost="true" hx-indicator="#busy" class="d-flex flex-column">` ~ busy
        ~ `<div class="page page-center"><div class="container container-tight py-4">`
        ~ `<div class="text-center mb-4 d-flex justify-content-center align-items-center gap-2 h2">` ~ icon("database")
        ~ `hdb Admin</div>` ~ content ~ `</div></div><div id="dialog-host"></div></body></html>`;
}

// --- Komponenten ---

string alert(string kind, string text) {
    auto symbol = kind == "success" ? "circle-check" : kind == "info" ? "alert-circle" : "alert-circle";
    return format(`<div class="alert alert-%s" role="%s"><div class="alert-icon">%s</div><div class="alert-description text-break">%s</div></div>`,
        kind, kind == "danger" ? "alert" : "status", icon(symbol), h(text));
}

/// Karte mit Kopf (Titel, Knöpfe) und Körper. `flush`: der Körper ist eine Tabelle ohne Innenabstand.
string card(string title, string body, string actions = "", bool flush = false) {
    auto r = `<div class="card mb-3">`;
    if (title.length || actions.length)
        r ~= `<div class="card-header"><h3 class="card-title">` ~ h(title) ~ `</h3>`
            ~ (actions.length ? `<div class="card-actions d-flex gap-2">` ~ actions ~ `</div>` : "") ~ `</div>`;
    r ~= flush ? body : `<div class="card-body">` ~ body ~ `</div>`;
    return r ~ `</div>`;
}

string empty(string title, string subtitle = "") {
    return `<div class="empty"><p class="empty-title">` ~ h(title) ~ `</p>`
        ~ (subtitle.length ? `<p class="empty-subtitle text-secondary">` ~ h(subtitle) ~ `</p>` : "") ~ `</div>`;
}

/// Farbiges Etikett: green, red, yellow, azure, secondary …
string badge(string text, string color) {
    return `<span class="badge bg-` ~ color ~ `-lt">` ~ h(text) ~ `</span>`;
}

/// Ergebnis-Tabelle. `actions` liefert für jede Zeile Knöpfe (rechts), `cell` kann eine Zelle selbst darstellen
/// (null: als Text). NULL-Werte erscheinen kursiv.
string dataTable(const Grid g, string delegate(size_t row) @safe actions = null, string emptyText = "No rows",
    string delegate(size_t row, size_t col) @safe cell = null) {
    if (g.columns.length == 0)
        return empty(emptyText);
    auto r = appender!string;
    r ~= `<div class="table-responsive"><table class="table table-vcenter table-striped card-table"><thead><tr>`;
    foreach (c; g.columns)
        r ~= `<th>` ~ h(c) ~ `</th>`;
    if (actions !is null)
        r ~= `<th class="w-1"></th>`;
    r ~= `</tr></thead><tbody>`;
    foreach (i, row; g.rows) {
        r ~= `<tr>`;
        foreach (j, v; row) {
            if (cell !is null) {
                auto custom = cell(i, j);
                if (custom !is null) {
                    r ~= `<td>` ~ custom ~ `</td>`;
                    continue;
                }
            }
            immutable isNull = i < g.nulls.length && j < g.nulls[i].length && g.nulls[i][j];
            r ~= isNull ? `<td><span class="null">NULL</span></td>` : `<td class="cell" title="` ~ h(v) ~ `">` ~ h(v) ~ `</td>`;
        }
        if (actions !is null)
            r ~= `<td class="actions">` ~ actions(i) ~ `</td>`;
        r ~= `</tr>`;
    }
    r ~= `</tbody></table></div>`;
    if (g.rows.length == 0)
        r ~= empty(emptyText);
    return r[];
}

/// Link als Knopf (normale Navigation, mit hx-boost).
string linkButton(string href, string label, string iconName = "", string cls = "") {
    return format(`<a class="btn %s" href="%s">%s%s</a>`, cls, h(href), icon(iconName), h(label));
}

/// Knopf, der einen Dialog vom Server lädt (GET href → #dialog-host).
string dialogButton(string href, string label, string iconName = "", string cls = "") {
    return format(`<button type="button" class="btn %s" hx-get="%s" hx-target="#dialog-host" hx-swap="innerHTML">%s%s</button>`,
        cls, h(href), icon(iconName), h(label));
}

/// Knopf, der per POST eine Aktion auslöst; mit `confirm` fragt htmx vorher nach.
string postButton(string action, string label, string iconName = "", string cls = "", string confirm = "",
    string[2][] hidden = null) {
    auto r = `<form method="post" action="` ~ h(action) ~ `"` ~ (confirm.length ? ` hx-confirm="` ~ h(confirm) ~ `"` : "") ~ `>`;
    foreach (f; hidden)
        r ~= `<input type="hidden" name="` ~ h(f[0]) ~ `" value="` ~ h(f[1]) ~ `">`;
    return r ~ `<button class="btn ` ~ cls ~ `">` ~ icon(iconName) ~ h(label) ~ `</button></form>`;
}

/// Vorformatierter Text (SQL, JSON, Berichte).
string pre(string text) {
    return `<pre class="app-pre">` ~ h(text) ~ `</pre>`;
}

/// Dialog nur zum Lesen.
string infoDialog(string title, string body, string size = "modal-lg") {
    return `<dialog class="app-dialog modal"><div class="modal-dialog modal-dialog-centered ` ~ size ~ `"><div class="modal-content">`
        ~ `<div class="modal-header"><h5 class="modal-title">` ~ h(title) ~ `</h5>`
        ~ `<button type="button" class="btn-close" data-close aria-label="Close"></button></div>`
        ~ `<div class="modal-body">` ~ body ~ `</div><div class="modal-footer">`
        ~ `<button type="button" class="btn" data-close autofocus>Close</button></div></div></div></dialog>`;
}

/// Formular, als Dialog oder als Karte. Die Felder entsprechen dem FormDialog des früheren GTK-Clients.
struct Form {
    string title, action, submit;
    string confirm; // Rückfrage vor dem Absenden
    bool danger; // Absenden-Knopf rot
    private string fields;
    private bool focused;

    this(string title, string action, string submit) {
        this.title = title;
        this.action = action;
        this.submit = submit;
    }

    private string focus() {
        if (focused)
            return "";
        focused = true;
        return " autofocus";
    }

    ref Form text(string name, string label, string value = "", string hint = "", string placeholder = "") return {
        fields ~= format(`<div class="mb-3"><label class="form-label">%s</label><input class="form-control" name="%s" value="%s"%s%s>%s</div>`,
            h(label), h(name), h(value), placeholder.length ? ` placeholder="` ~ h(placeholder) ~ `"` : "", focus(), hintHtml(hint));
        return this;
    }

    ref Form password(string name, string label, string hint = "") return {
        fields ~= format(`<div class="mb-3"><label class="form-label">%s</label><input class="form-control" type="password" name="%s" autocomplete="new-password"%s>%s</div>`,
            h(label), h(name), focus(), hintHtml(hint));
        return this;
    }

    ref Form number(string name, string label, string value, long min = 0, long max = long.max, string hint = "") return {
        fields ~= format(`<div class="mb-3"><label class="form-label">%s</label><input class="form-control" type="number" name="%s" value="%s" min="%s"%s%s>%s</div>`,
            h(label), h(name), h(value), min, max == long.max ? "" : ` max="` ~ max.to!string ~ `"`, focus(), hintHtml(hint));
        return this;
    }

    ref Form textarea(string name, string label, string value = "", int rows = 4, string hint = "") return {
        fields ~= format(`<div class="mb-3"><label class="form-label">%s</label><textarea class="form-control mono" name="%s" rows="%s"%s>%s</textarea>%s</div>`,
            h(label), h(name), rows, focus(), h(value), hintHtml(hint));
        return this;
    }

    /// Auswahl; `labels` zeigt andere Texte als die Werte (gleich lang wie `options`).
    ref Form choice(string name, string label, const string[] options, string selected, const string[] labels = null) return {
        auto r = `<div class="mb-3"><label class="form-label">` ~ h(label) ~ `</label><select class="form-select" name="`
            ~ h(name) ~ `"` ~ focus() ~ `>`;
        foreach (i, o; options)
            r ~= `<option value="` ~ h(o) ~ `"` ~ (o == selected ? " selected" : "") ~ `>`
                ~ h(labels.length > i ? labels[i] : o) ~ `</option>`;
        fields ~= r ~ `</select></div>`;
        return this;
    }

    /// Kontrollkästchen. `locked`: immer angehakt (wird trotzdem gesendet).
    ref Form flag(string name, string label, bool checked, bool locked = false, string value = "on") return {
        fields ~= format(`<label class="form-check"><input class="form-check-input" type="checkbox" name="%s" value="%s"%s%s>`
                ~ `<span class="form-check-label">%s</span></label>`, h(name), h(value), checked || locked ? " checked" : "",
                locked ? " disabled" : "", h(label));
        if (locked)
            fields ~= `<input type="hidden" name="` ~ h(name) ~ `" value="` ~ h(value) ~ `">`;
        return this;
    }

    ref Form hidden(string name, string value) return {
        fields ~= `<input type="hidden" name="` ~ h(name) ~ `" value="` ~ h(value) ~ `">`;
        return this;
    }

    ref Form note(string text) return {
        fields ~= `<p class="form-hint mb-3">` ~ h(text) ~ `</p>`;
        return this;
    }

    /// Fertiges Markup einfügen (etwa eine Überschrift im Formular).
    ref Form raw(string markup) return {
        fields ~= markup;
        return this;
    }

    private string open() const {
        return `<form method="post" action="` ~ h(action) ~ `"` ~ (confirm.length ? ` hx-confirm="` ~ h(confirm) ~ `"` : "");
    }

    private string submitButton() const {
        return `<button class="btn ` ~ (danger ? "btn-danger" : "btn-primary") ~ `">` ~ h(submit) ~ `</button>`;
    }

    /// Als modaler Dialog (für #dialog-host).
    string dialog() const {
        return `<dialog class="app-dialog modal"><div class="modal-dialog modal-dialog-centered">` ~ open()
            ~ ` class="modal-content"><div class="modal-header"><h5 class="modal-title">` ~ h(title) ~ `</h5>`
            ~ `<button type="button" class="btn-close" data-close aria-label="Close"></button></div>`
            ~ `<div class="modal-body">` ~ fields ~ `</div><div class="modal-footer">`
            ~ `<button type="button" class="btn me-auto" data-close>Cancel</button>` ~ submitButton()
            ~ `</div></form></div></dialog>`;
    }

    /// Als Karte im Seiteninhalt.
    string inline() const {
        return `<div class="card card-md">` ~ open() ~ ` class="card-body">`
            ~ (title.length ? `<h2 class="h2 text-center mb-4">` ~ h(title) ~ `</h2>` : "") ~ fields
            ~ `<div class="form-footer">` ~ submitButton().replace(`class="btn `, `class="btn w-100 `) ~ `</div></form></div>`;
    }
}

private string hintHtml(string hint) {
    return hint.length ? `<small class="form-hint">` ~ h(hint) ~ `</small>` : "";
}

/// 1234567 → 1.2 MB
string humanSize(long bytes) {
    if (bytes < 1024)
        return bytes.to!string ~ " B";
    if (bytes < 1024 * 1024)
        return format("%.1f KB", bytes / 1024.0);
    return format("%.1f MB", bytes / (1024.0 * 1024));
}

/// 2026-11-08T10:00:00.123Z → 2026-11-08 10:00:00
string shortTime(string iso) {
    return iso.length >= 19 ? iso[0 .. 19].replace("T", " ") : iso;
}

unittest {
    assert(h(`<a href="x">'&'</a>`) == "&lt;a href=&quot;x&quot;&gt;&#39;&amp;&#39;&lt;/a&gt;");
    assert(seg("a/b c") == "a%2Fb%20c");
    assert(queryString(["t", "a b"], ["empty", ""], ["w", "x='1'"]) == "?t=a%20b&w=x%3D'1'");
    assert(icon("database").length > 100 && icon("nope") == "");
    assert(asset("htmx.min.js")[1].length > 10_000 && asset("tabler.min.css")[0].startsWith("text/css") && asset("x")[0] == "");

    Grid g;
    g.columns = ["id", "note"];
    g.rows = [["1", "<b>"], ["2", "NULL"]];
    g.nulls = [[false, false], [false, true]];
    auto t = dataTable(g, (i) => "act" ~ i.to!string);
    assert(t.canFind("&lt;b&gt;") && t.canFind(`<span class="null">NULL</span>`) && t.canFind("act1"));

    auto f = Form("New user", "/users", "Create");
    f.text("name", "User name").password("password", "Password").flag("cat", "logs", false, true, "logs");
    auto d = f.dialog();
    assert(d.canFind(`name="name" value="" autofocus`) && !d.canFind(`type="password" name="password" autocomplete="new-password" autofocus`));
    assert(d.canFind(`disabled`) && d.canFind(`<input type="hidden" name="cat" value="logs">`));
    assert(humanSize(512) == "512 B" && humanSize(2048) == "2.0 KB" && shortTime("2026-11-08T10:00:00.123Z") == "2026-11-08 10:00:00");
}

private import std.algorithm : canFind, startsWith;
