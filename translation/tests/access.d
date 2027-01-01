/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Flows of the administration through the composition root: the built-in
/// login (tokens, lockout, password change), users and roles, tenants
/// (onboarding, plan quotas, suspension, offboarding), notifications,
/// central search, the audit log and German messages.
module tests.access;

import uim.platform.translation;

@safe:

version (unittest) {
  private enum string secret = "0123456789abcdef0123456789abcdef";
  private enum adminPassword = "admin password 1";

  private TenantId provider() {
    return TenantId("default");
  }

  private TranslationContainer container(ManualClock clock = null, IDocumentStore store = null) {
    Json[string] o;
    o["storage"] = "memory";
    o["authMode"] = "jwt";
    o["jwtSecret"] = secret;
    o["adminPassword"] = adminPassword;
    o["passwordIterations"] = 1000;
    auto c = new TranslationContainer(loadTranslationConfig(o, "/nonexistent"), store, clock);
    c.audit.log = false;
    c.engine.enforceScopes = true;
    assert(c.bootstrap() == "", "the configured password is not reported");
    return c;
  }

  private LoginResult login(TranslationContainer c, string user, string password, string tenant = "default") {
    return c.ports.authentication.login(LoginRequest(TenantId(tenant), user, password));
  }

  private bool refused(TranslationContainer c, string user, string password, string tenant = "default") {
    return failsWith(TranslationErrorKind.unauthorized, () { login(c, user, password, tenant); });
  }

  /// The request context a token of the login leads to.
  private RequestContext session(TranslationContainer c, string user, string password, string tenant = "default") {
    return resolveRequestContext("Bearer " ~ login(c, user, password, tenant).token.accessToken, "", "", "default",
      c.security.verifier);
  }

  private int status(scope void delegate() @safe dg) {
    try
      dg();
    catch (EntitySetException e)
      return e.status;
    return 0;
  }

  private Json json(string text) {
    return parseJsonString(text);
  }

  private bool has(Notification[] notes, string kind, string target) {
    return notes.any!(n => n.kind == kind && n.targetId == target);
  }
}

/// Login: the token carries tenant, user and scopes; lockout ends by itself or by an administrator.
unittest {
  auto clock = new ManualClock(nowStdTime());
  auto c = container(clock);
  auto ctx = session(c, "admin", adminPassword);
  assert(ctx.authenticated && ctx.tenantId == "default" && ctx.userId == "admin" && ctx.hasScope("Admin"));

  c.engine.create(ctx, "Users", json(`{"id":"dana","password":"developer password","roles":["Translator"]}`));
  assert(login(c, "dana", "developer password").scopes == ["Read", "Write"]);
  assert(refused(c, "nobody", "developer password") && refused(c, "../dana", "x"));

  foreach (_; 0 .. c.config.policy.maxFailedLogins)
    assert(refused(c, "dana", "wrong"));
  assert(refused(c, "dana", "developer password"), "temporarily locked");
  auto admin = Caller.withScopes("admin", ["Read", "Write", "Admin"]);
  assert(c.ports.notifications.list(provider, admin, "en").has("lockedUser", "dana"));
  assert(!c.ports.notifications.list(provider, Caller.withScopes("vic", ["Read"]), "en").has("lockedUser", "dana"),
    "administrators only");
  c.engine.invoke(ctx, "UnlockUser", json(`{"id":"dana"}`));
  login(c, "dana", "developer password");

  foreach (_; 0 .. c.config.policy.maxFailedLogins)
    assert(refused(c, "dana", "wrong"));
  clock.advance(c.config.policy.lockSeconds + 1);
  login(c, "dana", "developer password");

  auto types = c.audit.types;
  foreach (type; ["user.created", "login.succeeded", "login.failed", "login.locked", "user.unlocked"])
    assert(types.canFind(type), type);
}

/// Password change and own profile.
unittest {
  auto c = container();
  auto who = UserId("admin");
  bool change(TranslationErrorKind kind, string current, string next) {
    return failsWith(kind, () {
      c.ports.authentication.changePassword(ChangePasswordRequest(provider, who, current, next));
    });
  }

  assert(change(TranslationErrorKind.unauthorized, "wrong", "another password"));
  assert(change(TranslationErrorKind.invalid, adminPassword, adminPassword));
  assert(change(TranslationErrorKind.invalid, adminPassword, "short"));
  c.ports.authentication.changePassword(ChangePasswordRequest(provider, who, adminPassword, "another password"));
  assert(refused(c, "admin", adminPassword));
  login(c, "admin", "another password");

  UpdateProfileRequest r;
  r.tenantId = provider;
  r.actor = who;
  r.language = "de";
  r.displayName = "Ada";
  auto me = c.ports.authentication.updateProfile(r);
  assert(me.language == "de" && me.displayName == "Ada" && me.roles == ["Administrator"]);
  r.language = "xx";
  assert(failsWith(TranslationErrorKind.invalid, () { c.ports.authentication.updateProfile(r); }));
}

/// Users and roles: scopes, the last administrator, roles in use, no hashes in any row.
unittest {
  auto c = container();
  auto e = c.engine;
  auto admin = session(c, "admin", adminPassword);
  auto row = e.create(admin, "Users", json(`{"id":"vic","password":"viewer password"}`));
  assert(row["roles"][0].get!string == "Viewer", "default role");
  assert(!row.toString.canFind("pbkdf2") && !row.toString.canFind("viewer password"));
  assert(status(() { e.create(admin, "Users", json(`{"id":"vic","password":"viewer password"}`)); }) == 409);
  assert(status(() { e.create(admin, "Users", json(`{"id":"x","password":"some password","roles":["Nope"]}`)); }) == 404);

  auto viewer = session(c, "vic", "viewer password");
  assert(status(() { e.query(viewer, "Users", null); }) == 403);
  assert(status(() { e.query(viewer, "LogEntries", null); }) == 403);
  assert(status(() { e.create(viewer, "TranslationProjects", json(`{"name":"A","targetLanguages":["de"]}`)); }) == 403);
  assert(e.query(viewer, "TranslationProjects", null).total == 0, "Read is enough to read");

  assert(status(() { e.remove(admin, "Users", "admin"); }) == 422, "own account");
  assert(status(() { e.update(admin, "Users", "admin", json(`{"roles":["Viewer"]}`)); }) == 422, "last administrator");
  assert(status(() { e.update(admin, "Users", "admin", json(`{"locked":true}`)); }) == 422);

  auto role = e.create(admin, "Roles", json(`{"id":"Operator","name":"Operator","scopes":["Write"]}`));
  assert(role["scopes"].length == 2, "every scope implies Read");
  e.update(admin, "Users", "vic", json(`{"roles":["Operator"]}`));
  assert(login(c, "vic", "viewer password").scopes == ["Read", "Write"]);
  assert(status(() { e.remove(admin, "Roles", "Operator"); }) == 422, "in use");
  assert(status(() { e.remove(admin, "Roles", "Viewer"); }) == 422, "built in");
  assert(status(() { e.update(admin, "Roles", "Administrator", json(`{"scopes":["Read"]}`)); }) == 422);

  e.remove(admin, "Users", "vic");
  assert(!c.ports.users.hasAccess(provider, UserAccountId("vic")), "tokens of deleted users are refused");
  e.remove(admin, "Roles", "Operator");
}

/// Tenants: onboarding, isolation, quotas, suspension, offboarding.
unittest {
  auto c = container();
  auto e = c.engine;
  auto root = session(c, "admin", adminPassword);
  assert(status(() { e.create(root, "Tenants", json(`{"id":"default","adminPassword":"some password"}`)); }) == 422,
    "the provider is not registered");
  assert(status(() { e.create(root, "Tenants", json(`{"id":"acme","adminPassword":"short"}`)); }) == 400);
  auto row = e.create(root, "Tenants",
    json(`{"id":"acme","name":"ACME","plan":"free","maxProjects":1,"adminPassword":"acme admin password"}`));
  assert(row["projectQuota"].get!long == 1 && !row.toString.canFind("acme admin password"));

  auto acme = session(c, "admin", "acme admin password", "acme");
  assert(acme.tenantId == "acme");
  assert(refused(c, "admin", adminPassword, "acme"), "accounts belong to one tenant");
  assert(status(() { e.query(acme, "Tenants", null); }) == 403, "registry in the provider tenant only");

  auto p = e.create(acme, "TranslationProjects", json(`{"name":"Shop","targetLanguages":["DE"]}`));
  assert(p["targetLanguagesText"].get!string == "de");
  assert(status(() { e.create(acme, "TranslationProjects", json(`{"name":"Two","targetLanguages":["de"]}`)); }) == 422, "quota");
  assert(e.query(root, "TranslationProjects", null).total == 0, "isolated");
  assert(status(() { e.read(root, "TranslationProjects", p["id"].get!string); }) == 404, "isolated");
  e.create(root, "TranslationProjects", json(`{"name":"Shop","targetLanguages":["de"]}`)); // names are unique per tenant
  auto acmeAdmin = Caller.withScopes("admin", ["Read", "Admin"]);
  assert(c.ports.notifications.list(TenantId("acme"), acmeAdmin, "en").any!(n => n.kind == "quota"));

  e.update(root, "Tenants", "acme", json(`{"status":"suspended"}`));
  assert(!c.ports.tenants.isActive(TenantId("acme")) && refused(c, "admin", "acme admin password", "acme"));
  assert(c.ports.notifications.list(provider, acmeAdmin, "en").has("suspendedTenant", "acme"));
  assert(!c.workerTenants.canFind("acme"));
  e.update(root, "Tenants", "acme", json(`{"status":"active"}`));
  assert(c.workerTenants.canFind("acme"));
  login(c, "admin", "acme admin password", "acme");

  e.remove(root, "Tenants", "acme");
  auto gone = TenantId("acme");
  assert(c.repositories.projects.countAll(gone) == 0 && c.repositories.users.countAll(gone) == 0, "offboarded");
  assert(c.ports.users.listUsers(provider).length == 1);
}

/// Search, change notifications, audit log and German messages.
unittest {
  auto c = container();
  auto e = c.engine;
  auto root = session(c, "admin", adminPassword);
  c.ports.demoData.seed(provider, Caller.system("seed"));
  auto admin = Caller.withScopes("admin", ["Read", "Write", "Admin"]);
  auto viewer = Caller.withScopes("vic", ["Read"]);
  auto hits = c.ports.search.search(provider, "SHOP", 10, viewer);
  assert(hits[0].type == "project");
  assert(c.ports.search.search(provider, "speichern", 10, viewer)[0].type == "text", "translations are searched, too");
  assert(c.ports.search.search(provider, "admin", 50, admin).any!(h => h.type == "user"));
  assert(!c.ports.search.search(provider, "admin", 50, viewer).any!(h => h.type == "user"), "administrators only");
  assert(c.ports.search.search(provider, "e", 2, admin).length == 2);

  auto d = e.create(root, "TranslationProjects", json(`{"name":"Audit","targetLanguages":["de"]}`));
  auto notes = c.ports.notifications.list(provider, viewer, "de");
  assert(notes.any!(n => n.kind == "change" && n.targetId == d["id"].get!string && n.title.canFind("angelegt")));
  auto log = c.ports.auditLog.list(provider);
  assert(log.any!(l => l.eventType == "project.created") && log.any!(l => l.eventType == "project.translated"));
  assert(status(() { e.remove(root, "LogEntries", log[0].id.value); }) != 0, "read only");

  try {
    c.ports.users.getUser(provider, UserAccountId("ghost"));
    assert(false);
  } catch (TranslationException x)
    assert(x.localized("de") == "Benutzer 'ghost' wurde nicht gefunden" && x.localized("xx") == x.msg);
}

/// Accounts survive a restart (file storage); passwords are stored as salted hashes only.
unittest {
  import std.file : exists, readText, rmdirRecurse, tempDir;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  auto dir = buildPath(tempDir, "uim-translation-" ~ randomUUID.toString);
  auto file = buildPath(dir, "data.json");
  scope (exit)
    if (exists(dir))
      () @trusted { rmdirRecurse(dir); }();
  container(null, createDocumentStore(StorageSettings("file", file)));
  assert(!readText(file).canFind(adminPassword));
  login(container(null, createDocumentStore(StorageSettings("file", file))), "admin", adminPassword);
}
