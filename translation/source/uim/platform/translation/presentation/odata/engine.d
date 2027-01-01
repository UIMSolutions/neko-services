/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Binds the EDM model to the driving ports. The resulting engine serves
/// the OData and the REST controller. The use cases check the scopes of the
/// caller and record the changes in the audit log.
module uim.platform.translation.presentation.odata.engine;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// IEntitySetProvider that translates TranslationException.
class PortProvider : IEntitySetProvider {
  protected DelegateEntitySetProvider inner;

  this(DelegateEntitySetProvider inner) {
    this.inner = inner;
  }

  Json[] list(const RequestContext ctx) {
    return translated!(Json[])(() => inner.list(ctx));
  }

  Json get(const RequestContext ctx, string key) {
    return translated!Json(() => inner.get(ctx, key));
  }

  Json create(const RequestContext ctx, Json payload) {
    return translated!Json(() => inner.create(ctx, payload));
  }

  Json update(const RequestContext ctx, string key, Json payload) {
    return translated!Json(() => inner.update(ctx, key, payload));
  }

  void remove(const RequestContext ctx, string key) {
    translated!void(() { inner.remove(ctx, key); });
  }
}

/// The generic engine with localized messages (scopes, unknown properties, types).
class TranslationODataEngine : ODataEngine {
  this(ODataServiceModel model) {
    super(model);
  }

  override ODataPage query(const RequestContext ctx, string setName, const ODataQuery q) {
    return translated!ODataPage(() => super.query(ctx, setName, q));
  }

  override Json read(const RequestContext ctx, string setName, string key) {
    return translated!Json(() => super.read(ctx, setName, key));
  }

  override Json create(const RequestContext ctx, string setName, Json payload) {
    return translated!Json(() => super.create(ctx, setName, payload));
  }

  override Json update(const RequestContext ctx, string setName, string key, Json payload) {
    return translated!Json(() => super.update(ctx, setName, key, payload));
  }

  override void remove(const RequestContext ctx, string setName, string key) {
    translated!void(() { super.remove(ctx, setName, key); });
  }

  override Json invoke(const RequestContext ctx, string actionName, Json parameters) {
    return translated!Json(() => super.invoke(ctx, actionName, parameters));
  }
}

ODataEngine translationEngine(TranslationPorts ports, IClock clock, size_t maxPageSize = 0) {
  auto engine = new TranslationODataEngine(translationModel());

  Caller caller(const RequestContext ctx) {
    return callerOf(ctx, engine.enforceScopes);
  }

  /// A maintained resource; prepare builds the row function (with its lookups) once per request.
  PortProvider resource(TEntity, TId, TInput)(IManageResource!(TEntity, TId, TInput) port,
    Json delegate(TEntity) @safe delegate(const RequestContext) @safe prepare) {
    auto p = new DelegateEntitySetProvider;
    p.onList = (const RequestContext ctx) {
      auto row = prepare(ctx);
      return port.list(tenantOf(ctx), caller(ctx)).map!(e => row(e)).array;
    };
    p.onGet = (const RequestContext ctx, string key) {
      auto e = port.get(tenantOf(ctx), TId(key), caller(ctx));
      return prepare(ctx)(e);
    };
    p.onCreate = (const RequestContext ctx, Json payload) {
      auto e = port.create(createCommandOf!TInput(ctx, engine.enforceScopes, payload));
      return prepare(ctx)(e);
    };
    p.onUpdate = (const RequestContext ctx, string key, Json payload) {
      auto e = port.update(updateCommandOf!TInput(ctx, engine.enforceScopes, key, payload));
      return prepare(ctx)(e);
    };
    p.onRemove = (const RequestContext ctx, string key) { port.remove(tenantOf(ctx), TId(key), caller(ctx)); };
    return new PortProvider(p);
  }

  // ── projects, texts, glossary, jobs ──────────────────────────────────────
  /// Names of the projects, read once per request instead of once per row.
  string[string] projectNames(const RequestContext ctx) {
    string[string] names;
    foreach (p; ports.projects.list(tenantOf(ctx), caller(ctx)))
      names[p.id.value] = p.name;
    return names;
  }

  Json delegate(E) @safe plainRow(E)(const RequestContext) {
    return (E e) => entityRow(e);
  }

  Json delegate(E) @safe ownedRow(E)(const RequestContext ctx) {
    auto names = projectNames(ctx);
    return (E e) {
      auto j = entityRow(e);
      j["projectName"] = names.get(e.projectId.value, "");
      return j;
    };
  }

  engine.provide("TranslationProjects", resource!(TranslationProject, TranslationProjectId, ProjectInput)(ports.projects,
      &plainRow!TranslationProject))
    .provide("ProjectTexts", resource!(ProjectText, ProjectTextId, ProjectTextInput)(ports.texts, &ownedRow!ProjectText))
    .provide("GlossaryEntries", resource!(GlossaryEntry, GlossaryEntryId, GlossaryEntryInput)(ports.glossary,
      delegate Json delegate(GlossaryEntry) @safe(const RequestContext) => delegate Json(GlossaryEntry e) { auto j = entityRow(e); j["name"] = e.name; return j; }))
    .provide("TranslationJobs", resource!(TranslationJob, TranslationJobId, JobInput)(ports.jobs, &ownedRow!TranslationJob))
    .provide("CompanyMltrs", resource!(CompanyMltr, CompanyMltrId, CompanyMltrInput)(ports.mltrs, &plainRow!CompanyMltr));

  /// Reference data.
  PortProvider catalog(T)(T[] delegate() @safe values) {
    auto p = new DelegateEntitySetProvider;
    p.onList = (const RequestContext ctx) => values().map!(v => recordRow(v)).array;
    p.onGet = (const RequestContext ctx, string key) {
      foreach (v; values())
        if (v.id == key)
          return recordRow(v);
      throw new EntitySetException(404, "NotFound", T.stringof ~ " '" ~ key ~ "' not found");
    };
    return new PortProvider(p);
  }

  engine.provide("Languages", catalog(&ports.catalog.languages)).provide("TranslationDomains", catalog(&ports.catalog.domains))
    .provide("TextTypes", catalog(&ports.catalog.textTypes)).provide("Providers", catalog(&ports.catalog.providers));

  auto statistics = new DelegateEntitySetProvider;
  statistics.keyProperty = "tenantId";
  statistics.onGet = (const RequestContext ctx, string key) {
    auto s = ports.statistics.compute(tenantOf(ctx));
    auto j = recordRow(s);
    j["targetLanguagesText"] = s.targetLanguages.join(", ");
    return j;
  };
  engine.provide("Statistics", new PortProvider(statistics));

  auto settings = new DelegateEntitySetProvider;
  settings.keyProperty = "tenantId";
  settings.onGet = (const RequestContext ctx, string key) => settingsRow(ports.settings.get(tenantOf(ctx), caller(ctx)), tenantOf(ctx));
  settings.onUpdate = (const RequestContext ctx, string key, Json p) => settingsRow(ports.settings.update(tenantOf(ctx),
      changesOf!TenantSettingsInput(p), caller(ctx)), tenantOf(ctx));
  engine.provide("Settings", new PortProvider(settings));

  // ── actions ──────────────────────────────────────────────────────────────
  void onAction(string name, Json delegate(const RequestContext, Json) @safe run) {
    engine.handle(name, (const RequestContext ctx, Json p) => translated!Json(() => run(ctx, p)));
  }

  void onProject(string name, TranslationProject delegate(TenantId, TranslationProjectId, Json, Caller) @safe run) {
    onAction(name, (const RequestContext ctx, Json p) => entityRow(run(tenantOf(ctx), TranslationProjectId(textOf(p, "id")), p, caller(ctx))));
  }

  void onText(string name, ProjectText delegate(TenantId, ProjectTextId, Json, Caller) @safe run) {
    onAction(name, (const RequestContext ctx, Json p) {
      auto text = run(tenantOf(ctx), ProjectTextId(textOf(p, "id")), p, caller(ctx));
      return ownedRow!ProjectText(ctx)(text);
    });
  }

  void onJob(string name, TranslationJob delegate(TenantId, TranslationJobId, Caller) @safe run) {
    onAction(name, (const RequestContext ctx, Json p) {
      auto job = run(tenantOf(ctx), TranslationJobId(textOf(p, "id")), caller(ctx));
      return ownedRow!TranslationJob(ctx)(job);
    });
  }

  onProject("ActivateTranslationProject", (t, id, p, who) => ports.projects.activate(t, id, who));
  onProject("ArchiveTranslationProject", (t, id, p, who) => ports.projects.archive(t, id, who));
  onProject("ReopenTranslationProject", (t, id, p, who) => ports.projects.reopen(t, id, who));
  onProject("TranslateTranslationProject", (t, id, p, who) => ports.projects.translate(t, id, boolOf(p, "force"), who));
  onText("TranslateProjectText", (t, id, p, who) => ports.texts.translate(t, id, who));
  onText("SetTranslationProjectText", (t, id, p, who) => ports.texts.setTranslation(t, id, textOf(p, "language"), textOf(p, "text"), who));
  onText("ReviewProjectText", (t, id, p, who) => ports.texts.review(t, id, textOf(p, "language"), who));
  onText("FinishPostEditingProjectText", (t, id, p, who) => ports.texts.finishPostEditing(t, id, textOf(p, "language"), who));
  onText("SendBackProjectText", (t, id, p, who) => ports.texts.sendBack(t, id, textOf(p, "language"), who));
  onAction("ActivateCompanyMltr", (const RequestContext ctx, Json p) => entityRow(ports.mltrs.activate(tenantOf(ctx),
      CompanyMltrId(textOf(p, "id")), caller(ctx))));
  onJob("ProcessTranslationJob", (t, id, who) => ports.jobs.process(t, id, who));
  onJob("CancelTranslationJob", (t, id, who) => ports.jobs.cancel(t, id, who));
  onJob("RetryTranslationJob", (t, id, who) => ports.jobs.retry(t, id, who));
  onAction("TranslateTexts", (const RequestContext ctx, Json p) => recordRow(ports.translate.translateTexts(
      translateTextsRequest(ctx, engine.enforceScopes, p))));
  onAction("TranslateDocument", (const RequestContext ctx, Json p) => recordRow(ports.translate.translateDocument(
      translateDocumentRequest(ctx, engine.enforceScopes, p))));
  onAction("ProcessJobs", (const RequestContext ctx, Json p) => recordRow(ports.jobs.processPending(tenantOf(ctx),
      cast(size_t) max(0, longOf(p, "limit")), caller(ctx))));
  onAction("SeedDemoData", (const RequestContext ctx, Json p) => recordRow(ports.demoData.seed(tenantOf(ctx), caller(ctx))));

  // ── tenants, roles, users, audit log ─────────────────────────────────────
  engine.provide("Tenants", resource!(TenantEntry, TenantEntryId, TenantInput)(ports.tenants,
      (const RequestContext ctx) => (TenantEntry e) {
      auto t = TenantId(e.id.value);
      return tenantRow(e, ports.projects.list(t, Caller.system(systemActor)).length, ports.users.listUsers(t).length);
    }));
  engine.provide("Roles", resource!(Role, RoleId, RoleInput)(ports.roles, (const RequestContext ctx) {
      auto users = ports.users.listUsers(tenantOf(ctx));
      return (Role r) => roleRow(r, users.count!(u => u.hasRole(r.id.value)));
    }));

  Json rowOf(const RequestContext ctx, UserAccount u) {
    return userRow(u, ports.users.scopesOf(tenantOf(ctx), u), clock.now);
  }

  auto users = new DelegateEntitySetProvider;
  users.onList = (const RequestContext ctx) => ports.users.listUsers(tenantOf(ctx)).map!(u => rowOf(ctx, u)).array;
  users.onGet = (const RequestContext ctx, string key) => rowOf(ctx, ports.users.getUser(tenantOf(ctx), UserAccountId(key)));
  users.onCreate = (const RequestContext ctx, Json p) => rowOf(ctx, ports.users.createUser(createUserRequest(ctx, p)));
  users.onUpdate = (const RequestContext ctx, string key, Json p) => rowOf(ctx, ports.users.updateUser(
      updateUserRequest(ctx, key, p)));
  users.onRemove = (const RequestContext ctx, string key) {
    ports.users.deleteUser(tenantOf(ctx), UserAccountId(key), actorOf(ctx));
  };
  engine.provide("Users", new PortProvider(users));

  auto logs = new DelegateEntitySetProvider;
  logs.onList = (const RequestContext ctx) => ports.auditLog.list(tenantOf(ctx)).map!(e => logEntryRow(e)).array;
  logs.onGet = (const RequestContext ctx, string key) => logEntryRow(ports.auditLog.get(tenantOf(ctx), LogEntryId(key)));
  engine.provide("LogEntries", new PortProvider(logs));

  engine.handle("UnlockUser", (const RequestContext ctx, Json p) => translated!Json(() => rowOf(ctx,
      ports.users.unlockUser(tenantOf(ctx), UserAccountId(textOf(p, "id")), actorOf(ctx)))));
  engine.handle("PurgeLogs", (const RequestContext ctx, Json p) => translated!Json(() => Json([
      "entries": Json(ports.auditLog.purge(tenantOf(ctx), actorOf(ctx)).entries)
    ])));

  engine.maxPageSize = maxPageSize;
  engine.verify();
  return engine;
}
