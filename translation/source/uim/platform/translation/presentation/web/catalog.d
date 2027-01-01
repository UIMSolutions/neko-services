/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What the web console shows: lists, forms, actions and references of every
/// resource. The generic pages of the console render it. Labels are keys of
/// the text catalogue.
module uim.platform.translation.presentation.web.catalog;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

struct UiColumn {
  string name;
  string label;
  string type = "text"; /// text, status, enum, bool, time, link, texts, scopes, of, percent, secret
  string sub; /// property shown as second line
  string second; /// link: property with the id; of: property with the limit
  string target; /// link: key of the resource
  string prefix = "enum."; /// enum: text keys of the values
}

struct UiField {
  string name;
  string label;
  string type = "text"; /// text, area, code, bool, select, multi, list, ref, refs, number, password, email
  bool required;
  bool createOnly;
  string value; /// default of a new object
  string[] options; /// select, multi
  string prefix = "enum."; /// text keys of the options
  string source; /// ref, refs: key of the resource
  string hint; /// text key or example
  bool optionalOnEdit;
  string onlyField; /// shown only if this field …
  string onlyValue; /// … has one of these values ("git,abap")
}

struct UiAction {
  string name; /// OData action with the parameter id
  string label;
  string icon;
  string[] when; /// allowed statuses, empty = all
  string[] onlyIf; /// one of these boolean properties is set
  string confirm; /// text key
  string flag; /// boolean parameter that is set
}

/// Objects that refer to the shown one.
struct UiRelated {
  string key; /// resource
  string property; /// its property with the id of the shown object
  bool create; /// offer to create one
}

struct UiResource {
  string key; /// path segment; "nav.<key>" and "help.<key>"
  string set; /// entity set
  string type; /// type of search hits and notification targets
  string term; /// "term.<term>"
  string group;
  string icon;
  string readScope;
  string writeScope;
  string order = "name";
  bool descending;
  string title = "name";
  string filter; /// property of the filter above the list
  string filterLabel = "field.status";
  string[] filterValues;
  UiColumn[] columns;
  UiField[] fields;
  UiAction[] actions;
  UiColumn[] facts; /// additional read-only properties of the object page
  UiRelated[] related;
  bool noCreate;
  bool noEdit;
  bool noDelete;
  bool localLogin; /// only with the built-in login
  bool providerOnly;
  string owner; /// property with the id of the project; lists can be limited to one
  string locked; /// boolean property that forbids the deletion
  string confirmDelete = "ui.confirmDelete";
}

/// All resources in the order of the navigation.
const(UiResource)[] uiResources() {
  static const(UiResource)[] all; // built once per thread
  if (all.length == 0)
    all = buildResources();
  return all;
}

/// null if there is no such resource.
const(UiResource)* uiResource(string key) {
  auto found = uiResources.find!(r => r.key == key);
  return found.length ? &found[0] : null;
}

/// By the type of a search hit or notification ("project").
const(UiResource)* uiResourceOfType(string type) {
  auto found = uiResources.find!(r => r.type == type);
  return found.length ? &found[0] : null;
}

/// Media types of documents offered by the forms.
immutable string[] documentTypes = ["text/plain", "text/html", "text/markdown", "application/json", "text/x-java-properties",
  "application/x-xliff+xml"];

private UiResource[] buildResources() {
  auto status = UiColumn("status", "field.status", "status");
  auto changed = UiColumn("updatedAt", "field.changed", "time");
  auto languages = translationLanguages.map!(l => cast() l.id).array;
  auto providers = "" ~ domainEnumValues!TranslationProvider;
  auto subjects = "" ~ translationDomains.map!(d => cast() d.id).array;
  auto project = UiColumn("projectName", "term.project", "link", second: "projectId", target: "projects");
  auto source = UiField("sourceLanguage", "field.sourceLanguage", "select", true, options: languages, prefix: "language.", value: "en");
  auto target = UiField("targetLanguage", "field.targetLanguage", "select", true, options: languages, prefix: "language.", value: "de");
  auto provider = UiField("provider", "field.provider", "select", options: providers);
  auto subject = UiField("domainName", "field.domain", "select", options: subjects, prefix: "domain.");
  auto name = UiField("name", "field.name", required: true);
  auto description = UiField("description", "field.description", "area");

  return [
    // ── translation ─────────────────────────────────────────────────────
    UiResource("projects", "TranslationProjects", "project", "project", "translation", "folders", readScope, writeScope,
      filter: "status", filterValues: domainEnumValues!ProjectStatus,
      columns: [
        UiColumn("name", "field.name", sub: "description"), status, UiColumn("sourceLanguage", "field.sourceLanguage"),
        UiColumn("targetLanguages", "field.targetLanguages", "texts"), UiColumn("textCount", "nav.texts"),
        UiColumn("completionPercent", "field.completion", "percent")
      ],
      fields: [
        name, UiField("projectType", "field.projectType", "select", options: domainEnumValues!ProjectType, value: "api"),
        UiField("repositoryUrl", "field.repositoryUrl", required: true, hint: "https://git.example.com/shop.git", onlyField: "projectType",
          onlyValue: "git"),
        UiField("baseBranch", "field.baseBranch", onlyField: "projectType", onlyValue: "git", value: "main"),
        UiField("abapSystemId", "field.abapSystemId", required: true, onlyField: "projectType", onlyValue: "abap"), source, provider, subject,
        UiField("companyMltrId", "term.mltr", "ref", source: "mltrs"),
        UiField("targetLanguages", "field.targetLanguages", "multi", true, options: languages, prefix: "language."), description,
        UiField("reviewRequired", "field.reviewRequired", "bool"), UiField("postEditingRequired", "field.postEditingRequired", "bool"),
        UiField("escapeNonAscii", "field.escapeNonAscii", "bool")
      ],
      actions: [
        UiAction("ActivateTranslationProject", "ui.activate", "player-play", ["draft"]),
        UiAction("TranslateTranslationProject", "ui.translate", "language", ["draft", "active", "inProgress"]),
        UiAction("TranslateTranslationProject", "ui.retranslate", "refresh", ["active", "inProgress", "completed"], confirm: "ui.confirmRetranslate",
          flag: "force"),
        UiAction("ArchiveTranslationProject", "ui.archive", "archive", ["draft", "active", "inProgress", "completed"]),
        UiAction("ReopenTranslationProject", "ui.reopen", "restore", ["archived"])
      ],
      facts: [UiColumn("lastTranslatedAt", "field.lastTranslated", "time")],
      related: [UiRelated("texts", "projectId", true), UiRelated("jobs", "projectId", true)]),
    UiResource("texts", "ProjectTexts", "text", "text", "translation", "text-recognition", readScope, writeScope, filter: "status",
      filterValues: domainEnumValues!TextStatus, owner: "projectId",
      columns: [
        UiColumn("name", "field.textKey"), UiColumn("sourceText", "field.sourceText"), project, UiColumn("textType", "field.textType", "enum"),
        status
      ],
      fields: [
        UiField("projectId", "term.project", "ref", true, true, source: "projects"),
        UiField("name", "field.textKey", required: true, hint: "BUTTON_SAVE"),
        UiField("textType", "field.textType", "select", options: domainEnumValues!TextType, value: "uiText"),
        UiField("maxLength", "field.maxLength", "number", value: "0", hint: "ui.unlimitedHint"),
        UiField("sourceText", "field.sourceText", "area", true), UiField("context", "field.context", "area")
      ],
      actions: [
        UiAction("TranslateProjectText", "ui.translate", "language"),
        UiAction("ReviewProjectText", "ui.reviewAll", "circle-check", ["translated", "partial"])
      ]),
    UiResource("glossary", "GlossaryEntries", "glossary", "glossary", "translation", "book-2", readScope, writeScope, order: "sourceTerm",
      title: "sourceTerm",
      columns: [
        UiColumn("sourceTerm", "field.sourceTerm"), UiColumn("targetTerm", "field.targetTerm"),
        UiColumn("sourceLanguage", "field.sourceLanguage"), UiColumn("targetLanguage", "field.targetLanguage"),
        UiColumn("domainName", "field.domain", "enum", prefix: "domain."), UiColumn("mandatory", "field.mandatory", "bool")
      ],
      fields: [
        UiField("sourceTerm", "field.sourceTerm", required: true), UiField("targetTerm", "field.targetTerm", required: true), source, target,
        subject, UiField("mandatory", "field.mandatory", "bool"), UiField("caseSensitive", "field.caseSensitive", "bool"),
        UiField("context", "field.context", "area")
      ]),
    UiResource("mltrs", "CompanyMltrs", "mltr", "mltr", "translation", "database", readScope, writeScope, filter: "status",
      filterValues: domainEnumValues!MltrStatus,
      columns: [
        UiColumn("name", "field.name", sub: "description"), status, UiColumn("sourceLanguage", "field.sourceLanguage"),
        UiColumn("targetLanguages", "field.targetLanguages", "texts"), UiColumn("unitCount", "nav.texts")
      ],
      fields: [name, description], actions: [UiAction("ActivateCompanyMltr", "ui.activate", "player-play")]),
    UiResource("jobs", "TranslationJobs", "job", "job", "translation", "clock-play", readScope, writeScope, order: "createdAt",
      descending: true, filter: "status", filterValues: domainEnumValues!JobStatus, noEdit: true, owner: "projectId",
      columns: [
        UiColumn("name", "field.name", sub: "statusMessage"), status, UiColumn("jobType", "field.type", "enum"), project,
        UiColumn("qualityScore", "field.quality", "percent"), UiColumn("createdAt", "field.created", "time")
      ],
      fields: [
        UiField("jobType", "field.type", "select", createOnly: true, options: domainEnumValues!JobType, value: "document"),
        UiField("projectId", "term.project", "ref", true, true, source: "projects", onlyField: "jobType", onlyValue: "software"),
        UiField("sourceLanguage", "field.sourceLanguage", "select", true, true, options: languages, prefix: "language.", value: "en",
          onlyField: "jobType", onlyValue: "text,document"),
        UiField("targetLanguage", "field.targetLanguage", "select", false, true, options: "" ~ languages, prefix: "language."),
        provider, UiField("domainName", "field.domain", "select", options: subjects, prefix: "domain.", onlyField: "jobType",
          onlyValue: "text,document"),
        UiField("contentType", "field.contentType", "select", options: documentTypes.dup, value: "text/plain", onlyField: "jobType",
          onlyValue: "document"),
        UiField("content", "field.content", "code", true, true, onlyField: "jobType", onlyValue: "text,document")
      ],
      actions: [
        UiAction("ProcessTranslationJob", "ui.process", "player-play", ["pending"]),
        UiAction("CancelTranslationJob", "ui.cancel", "player-stop", ["pending"]),
        UiAction("RetryTranslationJob", "ui.retry", "refresh", ["failed", "cancelled"])
      ],
      facts: [
        UiColumn("translatedContent", "field.translation", "secret"), UiColumn("characterCount", "field.characters"),
        UiColumn("glossaryHits", "field.glossaryHits"), UiColumn("attempts", "field.attempts"),
        UiColumn("completedAt", "field.completedAt", "time")
      ]),

    // ── administration ──────────────────────────────────────────────────
    UiResource("users", "Users", "user", "user", "admin", "users", adminScope, adminScope,
      order: "id", title: "displayName", localLogin: true,
      columns: [
        UiColumn("id", "field.userName", sub: "displayName"), UiColumn("roles", "nav.roles", "texts"), UiColumn("email", "field.email"),
        UiColumn("locked", "field.locked", "bool"), UiColumn("lastLoginAt", "field.lastLogin", "time")
      ],
      fields: [
        UiField("id", "field.userName", required: true, createOnly: true, hint: "ui.idHint"), UiField("displayName", "field.displayName"),
        UiField("email", "field.email", "email"),
        UiField("language", "field.language", "select", options: supportedLanguages.dup, prefix: "language.", value: "en"),
        UiField("password", "field.password", "password", true, hint: "ui.passwordKeep", optionalOnEdit: true),
        UiField("roles", "nav.roles", "refs", true, source: "roles"), UiField("locked", "field.locked", "bool")
      ],
      actions: [UiAction("UnlockUser", "ui.unlock", "lock-open", onlyIf: ["locked", "temporarilyLocked"])],
      facts: [UiColumn("temporarilyLocked", "field.temporarilyLocked", "bool"), UiColumn("failedLogins", "field.failedLogins")]),
    UiResource("roles", "Roles", "role", "role", "admin", "id-badge-2", adminScope, adminScope, localLogin: true, locked: "builtIn",
      columns: [
        UiColumn("name", "field.name", sub: "description"), UiColumn("scopes", "field.scopes", "scopes"),
        UiColumn("builtIn", "field.builtIn", "bool"), UiColumn("userCount", "nav.users")
      ],
      fields: [
        UiField("id", "field.id", required: true, createOnly: true, hint: "ui.idHint"), name, description,
        UiField("scopes", "field.scopes", "multi", true, options: knownScopes.dup, prefix: "scope.")
      ]),
    UiResource("tenants", "Tenants", "tenant", "tenant", "admin", "building", adminScope, adminScope, providerOnly: true,
      filter: "status", filterValues: domainEnumValues!TenantStatus, confirmDelete: "ui.confirmTenant",
      columns: [
        UiColumn("name", "field.name", sub: "id"), UiColumn("plan", "field.plan", "enum"), status,
        UiColumn("projectCount", "nav.projects", "of", second: "projectQuota"), UiColumn("userCount", "nav.users", "of", second: "userQuota")
      ],
      fields: [
        UiField("id", "field.id", required: true, createOnly: true, hint: "ui.idHint"), name, description,
        UiField("plan", "field.plan", "select", options: domainEnumValues!TenantPlan, value: "standard"),
        UiField("status", "field.status", "select", options: domainEnumValues!TenantStatus),
        UiField("contactEmail", "field.contactEmail", "email"),
        UiField("maxProjects", "field.maxProjects", "number", hint: "ui.planHint"),
        UiField("maxTexts", "field.maxTexts", "number", hint: "ui.planHint"),
        UiField("maxUsers", "field.maxUsers", "number", hint: "ui.planHint"),
        UiField("adminUser", "field.adminUser", createOnly: true, value: "admin"),
        UiField("adminPassword", "field.adminPassword", "password", true, true)
      ]),
    UiResource("audit", "LogEntries", "log", "logEntry", "admin", "history", adminScope, adminScope,
      order: "createdAt", descending: true, title: "message", filter: "severity", filterLabel: "field.severity",
      filterValues: domainEnumValues!LogSeverity, noCreate: true, noEdit: true, noDelete: true,
      columns: [
        UiColumn("createdAt", "field.created", "time"), UiColumn("severity", "field.severity", "status"),
        UiColumn("category", "field.category", "enum"), UiColumn("eventType", "field.event"), UiColumn("actor", "term.user"),
        UiColumn("message", "field.message")
      ],
      facts: [UiColumn("details", "field.details")]),
  ];
}

/// The catalogue fits the service model and the texts.
unittest {
  import std.ascii : isLower;

  auto model = translationModel();
  void text(string key) {
    if (key.canFind('.') && key[0].isLower && !key.canFind("example") )
      assert(hasMessage(key), key);
  }

  foreach (r; uiResources) {
    auto set = model.find(r.set);
    assert(set !is null, r.set);
    text("nav." ~ r.key);
    text("help." ~ r.key);
    text("term." ~ r.term);
    text("group." ~ r.group);
    bool known(string property) {
      return property == "id" || set.properties.any!(p => p.name == property);
    }

    foreach (c; r.columns ~ r.facts) {
      assert(known(c.name) && (c.sub.length == 0 || known(c.sub)) && (c.second.length == 0 || known(c.second)), r.key ~ "." ~ c.name);
      assert(c.target.length == 0 || uiResource(c.target) !is null, c.target);
      text(c.label);
    }
    foreach (f; r.fields) {
      assert(known(f.name), r.key ~ "." ~ f.name);
      text(f.label);
      text(f.hint);
      assert(f.onlyField.length == 0 || r.fields.any!(o => o.name == f.onlyField), f.onlyField);
    }
    foreach (a; r.actions) {
      auto action = model.findAction(a.name);
      assert(action !is null && (a.flag.length == 0 || action.parameters.any!(p => p.name == a.flag)), a.name);
      text(a.label);
    }
    foreach (o; r.related)
      assert(uiResource(o.key) !is null);
    assert(known(r.order) && known(r.title) && (r.filter.length == 0 || known(r.filter)) && (r.owner.length == 0 || known(r.owner)));
  }
}
