/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The web console: server-side rendered pages (views/*.dt) with tabler.io and
/// htmx. The left sidebar holds the navigation, the right one the context
/// (caller, rights, notifications, help); both can be collapsed.
///
///   GET  {base}                          overview, POST {base}/seed
///   GET  {base}/o/:key[?q=&status=&page=]  list of a resource (htmx: only the table)
///   GET  {base}/o/:key/new, POST {base}/o/:key
///   GET  {base}/o/:key/:id, POST {base}/o/:key/:id
///   POST {base}/o/:key/:id/delete | {base}/o/:key/:id/action/:index
///   GET  {base}/translate, POST {base}/translate  texts without storing them (htmx: only the result)
///   POST {base}/texts/:id/translation | review | finish-post-editing | send-back  (htmx: only the translations)
///   GET  {base}/rights, POST {base}/rights/toggle, POST {base}/roles/:id/copy
///   GET  {base}/search?q=, {base}/help, {base}/panel/notifications
///   GET  {base}/settings, POST {base}/settings     settings of the tenant
///   POST {base}/logs/purge
///
/// Reads and changes go through the same ODataEngine as REST and OData:
/// validation, scopes, audit entries and messages are identical.
module uim.platform.translation.presentation.web.console;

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

/// Rows of a page of a list.
enum size_t rowsPerPage = 50;

/// Most objects shown on the page of the object they belong to.
enum size_t maxRelatedRows = 25;

/// Most projects on the overview.
enum size_t maxOpenProjects = 8;

/// JSON for an HTTP header: other characters than ASCII are escaped.
string asciiJson(Json j) {
  string r;
  foreach (wchar c; j.toString.to!wstring)
    if (c < 0x80)
      r ~= cast(char) c;
    else
      r ~= "\\u%04x".format(cast(uint) c);
  return r;
}

/// A property as text ("" for null).
private string valueText(Json row, string property) {
  if (property !in row)
    return "";
  auto v = row[property];
  if (v.type == Json.Type.null_ || v.type == Json.Type.undefined)
    return "";
  return v.type == Json.Type.string ? v.get!string : v.toString;
}

class WebConsoleController : WebSessionController {
  protected ODataEngine engine;

  this(ODataEngine engine, TranslationPorts ports, TranslationConfig config, SecuritySetup security) {
    super(ports, config, security);
    this.engine = engine;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);
    router.get(base, &overview);
    router.get(base ~ "/", &overview);
    router.post(base ~ "/seed", &seed);
    router.get(base ~ "/o/:key", &list);
    router.post(base ~ "/o/:key", &create);
    router.get(base ~ "/o/:key/new", &newObject);
    router.get(base ~ "/o/:key/:id", &show);
    router.post(base ~ "/o/:key/:id", &save);
    router.post(base ~ "/o/:key/:id/delete", &remove);
    router.post(base ~ "/o/:key/:id/action/:index", &run);
    router.get(base ~ "/translate", &translatePage);
    router.post(base ~ "/translate", &translate);
    router.post(base ~ "/texts/:id/translation", &setTranslation);
    router.post(base ~ "/texts/:id/review", &reviewTranslation);
    router.post(base ~ "/texts/:id/finish-post-editing", &finishPostEditing);
    router.post(base ~ "/texts/:id/send-back", &sendBack);
    router.get(base ~ "/rights", &rights);
    router.post(base ~ "/rights/toggle", &toggleRight);
    router.post(base ~ "/roles/:id/copy", &copyRole);
    router.post(base ~ "/logs/purge", &purgeLogs);
    router.get(base ~ "/search", &search);
    router.get(base ~ "/help", &help);
    router.get(base ~ "/settings", &settings);
    router.post(base ~ "/settings", &saveSettings);
    router.get(base ~ "/panel/notifications", &notifications);
    router.get(base ~ "/*", &unknown);
  }

  void unknown(HTTPServerRequest req, HTTPServerResponse res) {
    if (auto page = pageOf(req, res))
      problem(res, page, 404, "ui.noPage");
  }

  /// Run a change. Returns the message for the user if it is refused, else "".
  protected string attempt(WebPage page, ref int status, scope void delegate() @safe action) {
    try {
      action();
      return "";
    } catch (EntitySetException e) {
      status = e.status;
      return e.msg;
    } catch (TranslationException e) {
      status = statusOf(e.kind);
      return localizedMessage(e);
    } catch (Exception e) {
      logServiceEvent("error", "unhandled console error", Json(["error": Json(e.msg)]));
      status = 500;
      return page.t("ui.failed");
    }
  }

  /// All rows of an entity set matching the options (every page of the engine).
  protected Json[] rowsOf(WebPage page, string set, string[string] options = null) {
    Json[] rows;
    size_t skip;
    do {
      if (skip > 0)
        options["$skip"] = skip.to!string;
      auto part = engine.query(page.context, set, options);
      rows ~= part.rows;
      skip = part.nextSkip;
    }
    while (skip > 0);
    return rows;
  }

  // ── overview and help ─────────────────────────────────────────────────

  void overview(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, readScope))
      return;
    page.title = page.t("nav.overview");
    page.active = "overview";
    page.help = "help.overview";
    auto s = ports.statistics.compute(page.tenantId);

    KpiView total(string key, size_t count, string sub = "") {
      return KpiView(page.t("nav." ~ key), count.to!string, sub, uiResource(key).icon, page.listUrl(key), "bg-primary-lt");
    }

    auto totals = [
      total("projects", s.projects, page.t("enum.active") ~ ": " ~ s.projectsActive.to!string),
      total("texts", s.texts, page.t("enum.translated") ~ ": " ~ s.textsTranslated.to!string),
      total("glossary", s.glossaryEntries, page.t("field.mandatory") ~ ": " ~ s.glossaryMandatory.to!string),
      total("jobs", s.jobs, page.t("enum.completed") ~ ": " ~ s.jobsCompleted.to!string)
    ];

    KpiView state(string key, string status, size_t count, string css) {
      return KpiView(page.t("nav." ~ key) ~ ": " ~ page.enumText(status), count.to!string, "", uiResource(key).icon,
        page.listUrl(key) ~ "?status=" ~ status, count ? css : "bg-secondary-lt");
    }

    auto states = [
      state("texts", "reviewed", s.textsReviewed, "bg-green-lt"), state("jobs", "pending", s.jobsPending, "bg-blue-lt"),
      state("jobs", "failed", s.jobsFailed, "bg-red-lt")
    ];
    auto quality = cast(int) s.averageQuality;

    QuotaView quota(string key, long used, long limit) {
      return QuotaView(page.t("nav." ~ key), used.to!string ~ " / " ~ (limit > 0 ? limit.to!string : "∞"), page.listUrl(key), used, limit);
    }

    auto quotas = [quota("projects", s.projects, s.projectQuota), quota("texts", s.texts, s.textQuota)];
    auto seedable = page.can(writeScope) && s.projects + s.glossaryEntries + s.jobs == 0;
    auto open = ports.projects.list(page.tenantId, page.caller).filter!(p => !p.isArchived && p.completionPercent < 100)
      .array.sort!((x, y) => x.updatedAt > y.updatedAt).array;
    open = open[0 .. min(maxOpenProjects, open.length)];
    res.render!("overview.dt", page, totals, states, quotas, seedable, quality, open);
  }

  void seed(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOfChange(req, res, writeScope);
    if (page is null)
      return;
    int status;
    auto refused = attempt(page, status, () { engine.invoke(page.context, "SeedDemoData", Json.emptyObject); });
    back(req, res, base, refused.length ? "danger" : "success", refused.length ? refused : page.t("ui.created"));
  }

  /// All help topics that the caller needs, and the information about the program.
  void help(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    page.title = page.t("nav.help");
    page.active = "help";
    NavItem[] topics;
    foreach (g; page.navigation)
      topics ~= g.items.filter!(i => hasMessage("help." ~ i.key)).array;
    res.render!("help.dt", page, topics);
  }

  // ── settings of the tenant ───────────────────────────────────────────

  void settings(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, readScope))
      return;
    showSettings(res, page, engine.read(page.context, "Settings", ""));
  }

  protected void showSettings(HTTPServerResponse res, WebPage page, Json values) @trusted {
    page.title = page.t("nav.settings");
    page.active = "settings";
    auto language = valueText(values, "defaultLanguage");
    auto provider = valueText(values, "defaultProvider");
    auto retention = valueText(values, "logRetentionDays");
    auto editable = page.can(adminScope);
    auto providers = config.providers.dup;
    auto retentionDefault = config.policy.logRetentionDays.to!string;
    res.render!("settings.dt", page, language, provider, providers, retention, editable, retentionDefault);
  }

  void saveSettings(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, adminScope);
    if (page is null)
      return;
    auto values = Json.emptyObject;
    foreach (name; ["defaultLanguage", "defaultProvider", "logRetentionDays"])
      if (name in req.form) {
        auto text = req.form[name].strip;
        values[name] = name == "logRetentionDays" && text.length == 0 ? Json(0) : Json(text); // the engine reads the numbers
      }
    int status;
    auto refused = attempt(page, status, () { engine.update(page.context, "Settings", "", values); });
    if (refused.length) {
      page.flashKind = "danger";
      page.flash = refused;
      res.statusCode = status;
      return showSettings(res, page, values);
    }
    back(req, res, base ~ "/settings", "success", page.t("ui.saved"));
  }

  // ── generic lists and objects ─────────────────────────────────────────

  /// The resource of the path if the caller may see it; else null and an answer.
  protected const(UiResource)* resourceOf(HTTPServerRequest req, HTTPServerResponse res, WebPage page) {
    auto r = uiResource(req.params.get("key", ""));
    if (r is null) {
      problem(res, page, 404, "ui.noPage");
      return null;
    }
    if (!page.sees(*r)) {
      problem(res, page, 403, "ui.forbidden");
      return null;
    }
    page.active = r.key;
    page.help = "help." ~ r.key;
    return r;
  }

  void list(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    auto r = resourceOf(req, res, page);
    if (r is null)
      return;
    page.title = page.t("nav." ~ r.key);

    auto query = req.query.get("q", "").strip;
    auto status = req.query.get("status", "");
    if (!r.filterValues.canFind(status))
      status = "";
    auto number = max(1, numberOf(req.query.get("page", "1")));
    auto ownerField = r.owner;
    auto ownerId = r.owner.length ? req.query.get(r.owner, "") : "";

    ODataPage read(size_t wanted) {
      string[string] options = [
        "$orderby": r.order ~ (r.descending ? " desc" : ""), "$top": rowsPerPage.to!string,
        "$skip": ((wanted - 1) * rowsPerPage).to!string
      ];
      if (query.length)
        options["$search"] = query;
      string[string] conditions;
      if (status.length)
        conditions[r.filter] = status;
      if (ownerId.length)
        conditions[r.owner] = ownerId;
      if (conditions.length)
        options["$filter"] = filterOf(engine.model.find(r.set), conditions);
      return engine.query(page.context, r.set, options);
    }

    auto found = read(number);
    auto total = found.total;
    auto pages = max(1, (total + rowsPerPage - 1) / rowsPerPage);
    if (number > pages) {
      number = pages;
      found = read(number);
    }
    auto items = found.rows.map!(row => RowView(page.objectUrl(r.key, valueText(row, "id")), cellsOf(page, r.columns, row))).array;
    auto headers = r.columns.map!(c => page.t(c.label)).array;
    auto self = page.listUrl(r.key);
    auto filter = "?q=" ~ page.url(query) ~ "&status=" ~ page.url(status) ~ (ownerId.length ? "&" ~ r.owner ~ "=" ~ page.url(ownerId) : "");
    auto createLabel = !r.noCreate && page.can(r.writeScope) ? page.t("ui.create") : "";
    auto statuses = r.filterValues;
    auto statusLabel = r.filterLabel;
    auto purgeable = r.key == "audit";
    if (wantsPart(req))
      res.render!("list_table.dt", page, headers, items, total, number, pages, self, filter);
    else
      res.render!("list.dt", page, headers, items, total, number, pages, self, filter, query, status, statuses, statusLabel,
        createLabel, purgeable, ownerField, ownerId);
  }

  protected static size_t numberOf(string text) {
    try
      return min(text.to!uint, 1_000_000);
    catch (Exception)
      return 1;
  }

  protected CellView[] cellsOf(WebPage page, const UiColumn[] columns, Json row) {
    return columns.map!(c => cellOf(page, c, row)).array;
  }

  protected CellView cellOf(WebPage page, const UiColumn c, Json row) {
    CellView cell;
    auto text = valueText(row, c.name);
    cell.text = text;
    if (c.sub.length)
      cell.sub = valueText(row, c.sub);
    switch (c.type) {
    case "status":
      cell.kind = "badge";
      cell.text = page.enumText(text);
      cell.css = WebPage.statusColor(text);
      break;
    case "enum":
      cell.text = page.enumText(text, c.prefix);
      break;
    case "bool":
      cell.kind = "bool";
      cell.flag = text == "true";
      cell.text = page.t(cell.flag ? "ui.yes" : "ui.no");
      break;
    case "time", "secret":
      cell.kind = c.type;
      break;
    case "link":
      cell.kind = "link";
      if (text.length && page.sees(*uiResource(c.target)))
        cell.href = page.objectUrl(c.target, valueText(row, c.second));
      break;
    case "texts":
      cell.kind = "badges";
      cell.texts = textsOf(row, c.name);
      break;
    case "scopes":
      cell.kind = "badges";
      cell.texts = textsOf(row, c.name).map!(s => page.t("scope." ~ s)).array;
      break;
    case "percent":
      cell.kind = c.type;
      break;
    case "of":
      auto limit = valueText(row, c.second);
      cell.text = text ~ " / " ~ (limit.length && limit != "0" ? limit : "∞");
      break;
    default:
      break;
    }
    return cell;
  }

  void newObject(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    auto r = resourceOf(req, res, page);
    if (r is null || !allowed(res, page, r.writeScope))
      return;
    if (r.noCreate)
      return problem(res, page, 404, "ui.noPage");
    auto values = Json.emptyObject;
    foreach (f; r.fields)
      if (f.name in req.query && f.type != "password") // e.g. the project in links of its page
        values[f.name] = req.query[f.name];
      else if (f.value.length)
        values[f.name] = f.value;
    showObject(res, page, *r, "", values, Json.emptyObject);
  }

  void show(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    auto r = resourceOf(req, res, page);
    if (r is null)
      return;
    auto id = req.params["id"];
    auto row = storedRow(res, page, *r, id);
    if (row.isObject)
      showObject(res, page, *r, id, row, row);
  }

  /// The object, or an answer (404) and Json(null).
  protected Json storedRow(HTTPServerResponse res, WebPage page, const UiResource r, string id) {
    Json row = Json(null);
    int status;
    if (attempt(page, status, () { row = engine.read(page.context, r.set, id); }).length)
      problem(res, page, status == 404 ? 404 : 403, status == 404 ? "ui.nothingFound" : "ui.forbidden");
    return row;
  }

  /// The page of a new (id empty) or stored object. values: the entity, after
  /// a refused change overlaid with what the user entered.
  protected void showObject(HTTPServerResponse res, WebPage page, const UiResource r, string id, Json values, Json stored) @trusted {
    auto creating = id.length == 0;
    auto status = valueText(stored, "status");
    auto editable = page.can(r.writeScope) && (creating || !r.noEdit);

    FieldView[] fields;
    foreach (f; r.fields)
      if (creating || !f.createOnly || f.type != "password")
        fields ~= fieldOf(page, f, values, stored, creating, editable);

    FactView[] facts;
    UiAction[] actions;
    int[] actionIndex;
    RelatedView[] related;
    if (!creating) {
      auto columns = r.columns.filter!(c => !r.fields.any!(f => f.name == c.name || f.name == c.second)).array ~ r.facts;
      foreach (c; [
          UiColumn("id", "field.id"), UiColumn("createdBy", "field.createdBy"), UiColumn("createdAt", "field.created", "time"),
          UiColumn("updatedBy", "field.changedBy"), UiColumn("updatedAt", "field.changed", "time")
        ])
        if (!columns.any!(x => x.name == c.name) && !r.fields.any!(f => f.name == c.name))
          columns ~= c;
      foreach (c; columns) {
        auto cell = cellOf(page, c, stored);
        if (cell.text.length || cell.texts.length)
          facts ~= FactView(page.t(c.label), cell);
      }
      foreach (i, a; r.actions)
        if ((a.when.length == 0 || a.when.canFind(status)) && (a.onlyIf.length == 0 || a.onlyIf.any!(p => boolOf(stored, p)))
          && page.can(engine.model.findAction(a.name).scope_)) {
          actions ~= UiAction(a.name, a.label, a.icon, confirm: a.confirm);
          actionIndex ~= cast(int) i;
        }
      foreach (part; r.related)
        related ~= relatedOf(page, r, part, id);
    }

    auto title = valueText(stored, r.title);
    page.title = creating ? page.t("ui.new") ~ ": " ~ page.t("term." ~ r.term) : title.length ? title : page.t("term." ~ r.term);
    auto kind = page.t("term." ~ r.term);
    auto key = r.key;
    auto self = creating ? page.listUrl(r.key) : page.objectUrl(r.key, id);
    auto listUrl = page.listUrl(r.key);
    auto removable = !creating && !r.noDelete && page.can(r.writeScope) && !(r.locked.length && boolOf(stored, r.locked));
    auto removeLabel = page.t("ui.delete");
    auto confirmDelete = page.t(r.confirmDelete);
    string[] scopes;
    if (key == "users" && !creating)
      scopes = textsOf(stored, "scopes");
    UserAccount[] members;
    if (key == "roles" && !creating)
      members = ports.users.listUsers(page.tenantId).filter!(u => u.hasRole(id)).array;
    TranslationView[] translations;
    if (key == "texts" && !creating)
      translations = translationsOf(page, ProjectTextId(id));
    auto translatable = editable;
    auto downloadable = key == "projects" && valueText(stored, "projectType") == "file";
    auto withFiles = !creating && (key == "mltrs" || downloadable);
    FileView[] files;
    if (withFiles)
      files = filesOf(page, key, id);
    auto accepted = key == "mltrs" ? ".xlf,.xliff" : ".properties,.json,.xlf,.xliff,.xml,.strings";
    auto changeable = page.can(r.writeScope) && status != "archived";
    auto maxBytes = config.maxUploadBytes;
    res.render!("object.dt", page, translations, translatable, key, id, kind, creating, editable, status, fields, facts, actions, actionIndex, related, self,
      listUrl, removable, removeLabel, confirmDelete, scopes, members, withFiles, files, downloadable, accepted, changeable, maxBytes);
  }

  /// The files of a project or of a company MLTR.
  protected FileView[] filesOf(WebPage page, string key, string id) {
    if (key == "mltrs")
      return ports.mltrs.files(page.tenantId, CompanyMltrId(id), page.caller).map!(f => FileView(f.id.value, f.name,
          f.sourceLanguage ~ " → " ~ f.targetLanguage ~ " (" ~ f.units.length.to!string ~ ")")).array;
    return ports.files.list(page.tenantId, TranslationProjectId(id), page.caller).map!(f => FileView(f.id.value, f.name,
        "(" ~ f.textCount.to!string ~ ")")).array;
  }

  /// Objects that refer to the shown one, newest first.
  protected RelatedView relatedOf(WebPage page, const UiResource r, const UiRelated part, string id) {
    auto other = uiResource(part.key);
    RelatedView view;
    view.title = page.t("nav." ~ part.key);
    auto found = engine.query(page.context, other.set, [
      "$filter": part.property ~ " eq '" ~ id.replace("'", "''") ~ "'", "$orderby": "createdAt desc", "$top": maxRelatedRows.to!string
    ]);
    view.total = found.total;
    view.listUrl = page.listUrl(part.key) ~ "?" ~ part.property ~ "=" ~ page.url(id);
    foreach (row; found.rows)
      view.rows ~= RelatedRow(page.objectUrl(part.key, valueText(row, "id")), valueText(row, other.title), valueText(row, "status"));
    if (part.create && page.can(other.writeScope)) {
      view.createUrl = page.listUrl(part.key) ~ "/new?" ~ part.property ~ "=" ~ page.url(id);
      view.createLabel = page.t("ui.create");
    }
    return view;
  }

  // ── translations ──────────────────────────────────────────────────────

  /// Every target language of the project with its translation.
  protected TranslationView[] translationsOf(WebPage page, ProjectTextId id) {
    auto text = ports.texts.get(page.tenantId, id, page.caller);
    auto project = ports.projects.get(page.tenantId, text.projectId, page.caller);
    TranslationView[] views;
    foreach (language; project.targetLanguages) {
      auto t = translationFor(text.translations, language);
      views ~= TranslationView(language, page.enumText(language, "language."), translationLanguageOf(language).rightToLeft, t.text,
        t.language.length ? page.enumText(t.provider) : "", t.qualityScore, t.glossaryHits,
        translationStateOf(project, t), project.postEditingRequired && (t.postEdited || t.reviewed),
        text.maxLength > 0 && t.text.walkLength > text.maxLength, t.translatedAt);
    }
    return views;
  }

  void setTranslation(HTTPServerRequest req, HTTPServerResponse res) {
    changeTranslation(req, res, "SetTranslationProjectText", ["language", "text"]);
  }

  void reviewTranslation(HTTPServerRequest req, HTTPServerResponse res) {
    changeTranslation(req, res, "ReviewProjectText", ["language"]);
  }

  void finishPostEditing(HTTPServerRequest req, HTTPServerResponse res) {
    changeTranslation(req, res, "FinishPostEditingProjectText", ["language"]);
  }

  void sendBack(HTTPServerRequest req, HTTPServerResponse res) {
    changeTranslation(req, res, "SendBackProjectText", ["language"]);
  }

  /// Answers with the translations (htmx) or the page of the text.
  protected void changeTranslation(HTTPServerRequest req, HTTPServerResponse res, string action, const string[] parameters) @trusted {
    auto page = pageOfChange(req, res, writeScope);
    if (page is null)
      return;
    auto id = req.params["id"];
    auto p = Json(["id": Json(id)]);
    foreach (name; parameters)
      p[name] = req.form.get(name, "").replace("\r\n", "\n");
    int status;
    auto refused = attempt(page, status, () { engine.invoke(page.context, action, p); });
    if (!wantsPart(req))
      return back(req, res, page.objectUrl("texts", id), refused.length ? "danger" : "success", refused.length ? refused : page.t("ui.saved"));
    TranslationView[] translations;
    if (attempt(page, status, () { translations = translationsOf(page, ProjectTextId(id)); }).length)
      return back(req, res, page.listUrl("texts"), "danger", refused);
    if (refused.length)
      res.headers["HX-Trigger"] = asciiJson(Json(["console-error": Json(refused)]));
    auto translatable = true;
    res.render!("translations.dt", page, translations, id, translatable);
  }

  void translatePage(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, writeScope))
      return;
    showTranslate(req, res, page, TranslateTextsRequest(page.tenantId, page.caller, "en", "de"), "", TranslateTextsResult.init, "");
  }

  /// One text per line.
  void translate(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, writeScope);
    if (page is null)
      return;
    auto entered = req.form.get("texts", "").replace("\r\n", "\n");
    TranslateTextsRequest r;
    r.tenantId = page.tenantId;
    r.caller = page.caller;
    r.texts = entered.splitter('\n').map!(l => l.strip.idup).filter!(l => l.length > 0).array;
    static foreach (name; ["sourceLanguage", "targetLanguage", "provider", "domainName", "textType"])
      __traits(getMember, r, name) = req.form.get(name, "");
    TranslateTextsResult result;
    int status = 200;
    auto refused = attempt(page, status, () { result = ports.translate.translateTexts(r); });
    res.statusCode = refused.length ? status : 200;
    showTranslate(req, res, page, r, entered, result, refused);
  }

  protected void showTranslate(HTTPServerRequest req, HTTPServerResponse res, WebPage page, const TranslateTextsRequest r, string entered,
    const TranslateTextsResult result, string refused) @trusted {
    page.title = page.t("nav.translate");
    page.active = "translate";
    page.help = "help.translate";
    auto maxTexts = config.policy.limits.maxBatchSize;
    auto translated = result.translations;
    auto quality = result.averageQuality;
    if (wantsPart(req))
      return res.render!("translate_result.dt", page, translated, quality, refused);

    OptionView[] options(const string[] values, string chosen, string prefix = "enum.") {
      return values.map!(v => OptionView(v, page.enumText(v, prefix), v == chosen)).array;
    }

    auto languages = translationLanguages.map!(l => l.id).array;
    FieldView[] fields = [
      FieldView("sourceLanguage", page.t("field.sourceLanguage"), "select", options: options(languages, r.sourceLanguage, "language.")),
      FieldView("targetLanguage", page.t("field.targetLanguage"), "select", options: options(languages, r.targetLanguage, "language.")),
      FieldView("provider", page.t("field.provider"), "select", options: options("" ~ ports.catalog.providers.filter!(p => p.available)
          .map!(p => p.id).array, r.provider)),
      FieldView("domainName", page.t("field.domain"), "select", options: options("" ~ translationDomains.map!(d => d.id).array, r.domainName,
          "domain.")),
      FieldView("textType", page.t("field.textType"), "select", options: options(domainEnumValues!TextType, r.textType))
    ];
    res.render!("translate.dt", page, fields, entered, maxTexts, translated, quality, refused);
  }

  protected FieldView fieldOf(WebPage page, const UiField f, Json values, Json stored, bool creating, bool editable) {
    FieldView v;
    v.name = f.name;
    v.label = page.t(f.label);
    v.type = f.type == "refs" ? "multi" : f.type == "ref" ? "select" : f.type;
    v.value = f.type == "password" ? "" : f.type == "list" && f.name in values && values[f.name].type == Json.Type.array
      ? textsOf(values, f.name).join(", ") : valueText(values, f.name);
    v.hint = f.type == "password" && creating ? page.t("ui.passwordRules", config.policy.minPasswordLength.to!string) : page.t(f.hint);
    v.required = f.required && (creating || !f.optionalOnEdit);
    v.disabled = !editable || (f.createOnly && !creating);

    auto chosen = f.name in values && values[f.name].type == Json.Type.array ? textsOf(values, f.name) : [v.value];
    v.onlyField = f.onlyField;
    v.onlyValue = f.onlyValue;
    if (f.type == "select" && v.value.length && !f.options.canFind(v.value)) // set by another interface
      v.options ~= OptionView(v.value, page.enumText(v.value, f.prefix), true);
    foreach (o; f.options)
      v.options ~= OptionView(o, page.enumText(o, f.prefix), chosen.canFind(o));
    if (f.source.length) {
      if (f.type == "ref" && (!f.required || creating))
        v.options ~= OptionView("", "–", v.value.length == 0);
      foreach (row; rowsOf(page, uiResource(f.source).set, ["$orderby": uiResource(f.source).order])) {
        auto id = valueText(row, "id");
        auto name = valueText(row, uiResource(f.source).title);
        v.options ~= OptionView(id, name.length ? name : id, chosen.canFind(id));
      }
    }
    return v;
  }

  /// The fields of a posted form as payload; stored (null for a new object):
  /// only changed values are sent.
  protected static Json payloadOf(HTTPServerRequest req, const UiResource r, Json stored) @trusted {
    auto creating = !stored.isObject;
    auto body = Json.emptyObject;
    foreach (f; r.fields) {
      if (f.createOnly && !creating)
        continue;
      if (f.onlyField.length && !f.onlyValue.splitter(",").canFind(req.form.get(f.onlyField, "")))
        continue;
      auto text = req.form.get(f.name, "");
      Json value;
      switch (f.type) {
      case "bool":
        value = Json(text == "on");
        break;
      case "list":
        value = textsJson(text.splitter!(c => c == ',' || c == '\n').map!(v => v.strip.idup).filter!(v => v.length > 0).array);
        break;
      case "multi", "refs":
        value = textsJson(req.form.getAll(f.name).filter!(v => v.length > 0).array);
        break;
      case "number":
        try
          value = Json(text.strip.length ? text.strip.to!long : 0);
        catch (ConvException)
          value = Json(text); // refused by the engine
        break;
      case "password":
        if (text.length == 0)
          continue;
        value = Json(text);
        break;
      case "area", "code":
        value = Json(text.replace("\r\n", "\n"));
        break;
      default:
        value = Json(text.strip);
        break;
      }
      if (creating ? value.type != Json.Type.string || value.get!string.length > 0
        : f.type == "password" || value.toString != stored[f.name].toString && !(value == Json("") && valueText(stored, f.name).length == 0))
        body[f.name] = value;
    }
    return body;
  }

  void create(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOf(req, res);
    if (page is null)
      return;
    auto r = resourceOf(req, res, page);
    if (r is null || !allowed(res, page, r.writeScope))
      return;
    if (!csrfMatches(req))
      return problem(res, page, 403, "ui.expiredPage");
    if (r.noCreate)
      return problem(res, page, 404, "ui.noPage");
    auto body = payloadOf(req, *r, Json(null));
    string id;
    int status;
    auto refused = attempt(page, status, () { id = valueText(engine.create(page.context, r.set, body), "id"); });
    if (refused.length)
      return showRefused(res, page, *r, "", body, Json.emptyObject, status, refused);
    back(req, res, page.objectUrl(r.key, id), "success", page.t("ui.created"));
  }

  /// Show the form again with the entered values.
  protected void showRefused(HTTPServerResponse res, WebPage page, const UiResource r, string id, Json values, Json stored,
    int status, string message) {
    page.flashKind = "danger";
    page.flash = message;
    res.statusCode = status;
    showObject(res, page, r, id, values, stored);
  }

  /// Page, resource and id of a change of an object; false: answered.
  protected bool changeOf(HTTPServerRequest req, HTTPServerResponse res, out WebPage page, out const(UiResource)* r) {
    page = pageOfChange(req, res);
    if (page is null)
      return false;
    r = resourceOf(req, res, page);
    return r !is null;
  }

  void save(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    WebPage page;
    const(UiResource)* r;
    if (!changeOf(req, res, page, r) || !allowed(res, page, r.writeScope))
      return;
    if (r.noEdit)
      return problem(res, page, 404, "ui.noPage");
    auto id = req.params["id"];
    auto stored = storedRow(res, page, *r, id);
    if (!stored.isObject)
      return;
    auto body = payloadOf(req, *r, stored);
    int status;
    auto refused = body.length == 0 ? "" : attempt(page, status, () { engine.update(page.context, r.set, id, body); });
    if (refused.length) {
      auto values = stored.clone;
      foreach (string name, value; body)
        values[name] = value;
      return showRefused(res, page, *r, id, values, stored, status, refused);
    }
    back(req, res, page.objectUrl(r.key, id), "success", page.t("ui.saved"));
  }

  void remove(HTTPServerRequest req, HTTPServerResponse res) {
    WebPage page;
    const(UiResource)* r;
    if (!changeOf(req, res, page, r) || !allowed(res, page, r.writeScope))
      return;
    auto id = req.params["id"];
    int status;
    auto refused = attempt(page, status, () { engine.remove(page.context, r.set, id); });
    if (refused.length)
      return back(req, res, page.objectUrl(r.key, id), "danger", refused);
    back(req, res, page.listUrl(r.key), "success", page.t("ui.deleted"));
  }

  void run(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    WebPage page;
    const(UiResource)* r;
    if (!changeOf(req, res, page, r))
      return;
    auto index = numberOf(req.params["index"]);
    if (index >= r.actions.length || req.params["index"] != index.to!string)
      return problem(res, page, 404, "ui.noPage");
    auto a = r.actions[index];
    if (!allowed(res, page, engine.model.findAction(a.name).scope_))
      return;
    auto id = req.params["id"];
    auto parameters = Json(["id": Json(id)]);
    if (a.flag.length)
      parameters[a.flag] = true;
    int status;
    auto refused = attempt(page, status, () { engine.invoke(page.context, a.name, parameters); });
    auto target = page.objectUrl(r.key, id);
    if (refused.length)
      return back(req, res, target, "danger", refused);
    back(req, res, target, "success", page.t("ui.saved"));
  }

  void purgeLogs(HTTPServerRequest req, HTTPServerResponse res) {
    auto page = pageOfChange(req, res, adminScope);
    if (page is null)
      return;
    int status;
    Json result;
    auto refused = attempt(page, status, () { result = engine.invoke(page.context, "PurgeLogs", Json.emptyObject); });
    back(req, res, page.listUrl("audit"), refused.length ? "danger" : "success", refused.length ? refused
        : page.t("ui.total", valueText(result, "entries")) ~ " – " ~ page.t("ui.deleted"));
  }

  // ── roles and rights ──────────────────────────────────────────────────

  void rights(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, adminScope))
      return;
    if (!page.sees(*uiResource("roles")))
      return problem(res, page, 404, "ui.noPage");
    page.title = page.t("nav.rights");
    page.active = "rights";
    page.help = "help.rights";
    auto roles = ports.roles.list(page.tenantId, page.caller)
      .sort!((a, b) => a.builtIn != b.builtIn ? a.builtIn : a.name.toLower < b.name.toLower, SwapStrategy.stable).array;
    auto users = ports.users.listUsers(page.tenantId).sort!((a, b) => a.id.value < b.id.value).array;
    string[][string] scopesOf;
    foreach (u; users)
      scopesOf[u.id.value] = effectiveScopes(roles, u.roles);
    auto resources = uiResources;
    res.render!("rights.dt", page, roles, users, scopesOf, resources);
  }

  /// htmx: grant or revoke one right of a role; answers with the row of the matrix.
  void toggleRight(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, adminScope);
    if (page is null)
      return;
    auto id = RoleId(req.form.get("role", ""));
    auto scope_ = req.form.get("scope", "");
    int status;
    auto refused = attempt(page, status, () {
      auto role = ports.roles.get(page.tenantId, id, page.caller);
      auto scopes = role.grants(scope_) ? role.scopes.filter!(s => s != scope_).array : role.scopes ~ scope_;
      engine.update(page.context, "Roles", id.value, Json(["scopes": textsJson(scopes)]));
    });
    if (refused.length)
      res.headers["HX-Trigger"] = asciiJson(Json(["console-error": Json(refused)]));
    Role role;
    if (attempt(page, status, () { role = ports.roles.get(page.tenantId, id, page.caller); }).length)
      return res.writeBody("", 200, "text/html; charset=UTF-8");
    res.render!("rights_row.dt", page, role);
  }

  /// A new role with the rights of another one.
  void copyRole(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOfChange(req, res, adminScope);
    if (page is null)
      return;
    auto id = req.params["id"];
    auto wanted = req.form.get("id", "").strip;
    int status;
    auto refused = attempt(page, status, () {
      auto source = ports.roles.get(page.tenantId, RoleId(id), page.caller);
      engine.create(page.context, "Roles", Json([
          "id": Json(wanted), "name": Json(wanted), "description": Json(source.description), "scopes": textsJson(source.scopes)
        ]));
    });
    if (refused.length)
      return back(req, res, page.objectUrl("roles", id), "danger", refused);
    back(req, res, page.objectUrl("roles", wanted), "success", page.t("ui.created"));
  }

  // ── search, monitoring, right sidebar ─────────────────────────────────

  void search(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, readScope))
      return;
    auto query = req.query.get("q", "").strip;
    page.title = page.t("ui.search");
    auto hits = ports.search.search(page.tenantId, query, maxSearchHits, page.caller)
      .filter!(h => page.typeUrl(h.type, h.id).length > 0).array;
    res.render!("search.dt", page, query, hits);
  }

  void notifications(HTTPServerRequest req, HTTPServerResponse res) @trusted {
    auto page = pageOf(req, res);
    if (page is null || !allowed(res, page, readScope))
      return;
    auto all = ports.notifications.list(page.tenantId, page.caller, page.lang);
    auto items = all[0 .. min(12, all.length)];
    res.render!("panel_notifications.dt", page, items);
  }
}

///
unittest {
  auto j = Json(["console-error": Json("Rolle „Prüfer“ 😀 ロール")]);
  auto text = asciiJson(j);
  assert(text.all!(c => c < 0x80) && parseJsonString(text) == j);
}
