/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Backup and restore, export and import, and every storage across a restart.
///
/// PostgreSQL and MongoDB are tested if TRANSLATION_TEST_POSTGRES_URL or
/// TRANSLATION_TEST_MONGO_URI name an empty database (scripts/test-storages.sh).
module tests.data;

import uim.platform.translation;

@safe:

version (unittest) {
  private enum provider = TenantId("default");
  private enum acme = TenantId("acme");

  private TranslationContainer container(IDocumentStore store = null) {
    Json[string] o;
    o["storage"] = "memory";
    o["adminPassword"] = "admin password 1";
    o["passwordIterations"] = 1000;
    auto c = new TranslationContainer(loadTranslationConfig(o, "/nonexistent"), store);
    c.audit.log = false;
    c.bootstrap();
    return c;
  }

  private Caller admin() {
    return Caller.withScopes("admin", knownScopes);
  }

  /// Provider and tenant "acme", both with demo data.
  private TranslationContainer filled(IDocumentStore store = null) {
    auto c = container(store);
    TenantInput i;
    i.adminPassword = "acme password 1";
    c.ports.tenants.create(createCommand(provider, admin, "acme", i));
    c.ports.demoData.seed(provider, admin);
    c.ports.demoData.seed(acme, admin);
    return c;
  }

  /// Every translation as "project/key/language=text".
  private string[] translationsOf(TranslationContainer c, TenantId t) {
    string[] all;
    foreach (p; c.ports.projects.list(t, admin))
      foreach (x; c.ports.texts.byProject(t, p.id, admin))
        foreach (tr; x.translations)
          all ~= p.name ~ "/" ~ x.name ~ "/" ~ tr.language ~ "=" ~ tr.text;
    return all.sort.array;
  }

  private ProjectInput project(string name) {
    ProjectInput i;
    i.name = name;
    i.targetLanguages = ["de"];
    return i;
  }

  private bool canLogin(TranslationContainer c, string password, string tenant) {
    return !failsWith(TranslationErrorKind.unauthorized, () {
      c.ports.authentication.login(LoginRequest(TenantId(tenant), "admin", password));
    });
  }

  /// Fails after some writes, without transactions (like MongoDB).
  private class FailingStore : BatchingMemoryDocumentStore {
    int writesLeft = int.max;

    override void put(string collection, string tenantId, string key, Json document) {
      if (writesLeft-- == 0)
        throw new Exception("disk full");
      super.put(collection, tenantId, key, document);
    }
  }
}

/// A backup of one tenant: back to the former state, other tenants untouched.
unittest {
  auto c = filled();
  auto before = translationsOf(c, acme);
  auto logs = c.ports.auditLog.list(acme).length;
  auto backup = c.ports.backups.create(acme, false, admin);
  assert(!backup.canFind("acme password"));

  foreach (p; c.ports.projects.list(acme, admin))
    c.ports.projects.remove(acme, p.id, admin);
  c.ports.projects.create(createCommand(acme, admin, "", project("New")));

  auto r = c.ports.backups.restore(acme, backup, admin);
  assert(r.tenants == 1 && translationsOf(c, acme) == before && translationsOf(c, provider).length == 15);
  assert(c.ports.glossary.list(acme, admin).length == 3 && canLogin(c, "acme password 1", "acme"));
  assert(c.ports.auditLog.list(acme).length > logs, "the audit log only grows");
  assert(c.ports.projects.list(acme, admin).map!(p => p.name).array == ["Webshop"]);
}

/// A backup of the service: all tenants and the registry.
unittest {
  auto c = filled();
  auto backup = c.ports.backups.create(provider, true, admin);
  auto other = container(); // a new installation
  TenantInput i;
  i.adminPassword = "other password 1";
  other.ports.tenants.create(createCommand(provider, admin, "other", i));
  assert(other.ports.backups.restore(provider, backup, admin).tenants == 2);
  assert(translationsOf(other, acme) == translationsOf(c, acme) && canLogin(other, "acme password 1", "acme"));
  assert(other.ports.tenants.activeTenants == ["acme"] && !canLogin(other, "other password 1", "other"));
}

/// What is refused, and that nothing changes then.
unittest {
  auto c = filled();
  auto ofAcme = c.ports.backups.create(acme, false, admin);
  auto ofAll = c.ports.backups.create(provider, true, admin);
  auto writer = Caller.withScopes("eve", [readScope, writeScope]);
  assert(failsWith(TranslationErrorKind.forbidden, () { c.ports.backups.create(acme, false, writer); }));
  assert(failsWith(TranslationErrorKind.forbidden, () { c.ports.backups.restore(acme, ofAcme, writer); }));
  assert(failsWith(TranslationErrorKind.forbidden, () { c.ports.backups.create(acme, true, admin); }));
  assert(failsWith(TranslationErrorKind.forbidden, () { c.ports.backups.restore(acme, ofAll, admin); }));
  assert(failsWith(TranslationErrorKind.ruleViolation, () { c.ports.backups.restore(provider, ofAcme, admin); }));

  // manipulated backups with a correct checksum
  auto format = new JsonBackupFormat;
  void refused(scope void delegate(ref TenantData) @safe change, TranslationErrorKind kind) {
    auto b = format.decode(ofAcme);
    change(b.tenants[0]);
    auto text = format.encode(b);
    assert(failsWith(kind, () { c.ports.backups.restore(acme, text, admin); }));
  }

  refused((ref TenantData d) { d.projects[0].tenantId = provider; }, TranslationErrorKind.invalid);
  refused((ref TenantData d) { d.projects[0].targetLanguages = ["xx"]; }, TranslationErrorKind.invalid);
  refused((ref TenantData d) { d.projects ~= d.projects[0]; }, TranslationErrorKind.invalid);
  refused((ref TenantData d) { d.projects = null; }, TranslationErrorKind.invalid);
  refused((ref TenantData d) { d.users[0].locked = true; }, TranslationErrorKind.ruleViolation);
  refused((ref TenantData d) {
    TenantEntry e;
    e.id = TenantEntryId("evil");
    e.tenantId = acme;
    e.name = "evil";
    d.tenants = [e];
  }, TranslationErrorKind.invalid);
  c.ports.tenants.update(updateCommand(provider, admin, "acme", TenantInput("acme", "", "free", "active", "admin", "", "", 0, 1),
      "plan", "maxTexts"));
  assert(failsWith(TranslationErrorKind.ruleViolation, () { c.ports.backups.restore(acme, ofAcme, admin); }), "quota");
  assert(translationsOf(c, acme).length == 15 && canLogin(c, "acme password 1", "acme"));
}

/// A restore that fails halfway leaves the former data, also without transactions.
unittest {
  auto store = new FailingStore;
  auto c = filled(store);
  auto backup = c.ports.backups.create(acme, false, admin);
  c.ports.projects.create(createCommand(acme, admin, "", project("New")));
  store.writesLeft = 3;
  bool failed;
  try
    c.ports.backups.restore(acme, backup, admin);
  catch (Exception e)
    failed = e.msg == "disk full";
  assert(failed && translationsOf(c, acme).length == 15 && canLogin(c, "acme password 1", "acme"));
  assert(c.ports.projects.list(acme, admin).length == 2);
}

/// A backup without users (desktop) keeps those of the server.
unittest {
  auto c = container();
  auto desktop = new TranslationContainer(loadTranslationConfig(["mode": Json("desktop"), "desktopStorage": Json("memory")],
      "/nonexistent"));
  desktop.audit.log = false;
  desktop.ports.demoData.seed(provider, admin);
  c.ports.backups.restore(provider, desktop.ports.backups.create(provider, false, admin), admin);
  assert(translationsOf(c, provider).length == 15 && canLogin(c, "admin password 1", "default"));
}

/// JSON: everything into another installation, then again without and with overwriting.
unittest {
  auto c = filled(), other = container();
  auto data = c.ports.exchange.exportData(acme, "", DataFormat.json, admin);
  assert(!data.canFind("pbkdf2"));
  auto r = other.ports.exchange.importData(provider, "", DataFormat.json, data, false, admin);
  assert(r.created == 9 && r.problems.length == 0);
  assert(translationsOf(other, provider) == translationsOf(c, acme));
  auto shop = other.ports.projects.resolve(provider, "Webshop", admin);
  assert(shop.status == ProjectStatus.completed && shop.textCount == 5 && shop.completionPercent == 100);
  r = other.ports.exchange.importData(provider, "", DataFormat.json, data, false, admin);
  assert(r.skipped == 9 && r.created == 0);
  r = other.ports.exchange.importData(provider, "", DataFormat.json, data, true, admin);
  assert(r.updated == 9 && r.problems.length == 0);
  assert(failsWith(TranslationErrorKind.forbidden, () {
      other.ports.exchange.importData(provider, "", DataFormat.json, data, false, Caller.withScopes("v", [readScope]));
    }));
  foreach (bad; ["", "[]", `{"format":"uim-translation-export","resources":{"users":[]}}`])
    assert(failsWith(TranslationErrorKind.invalid, () {
        other.ports.exchange.importData(provider, "", DataFormat.json, bad, false, admin);
      }));
}

/// CSV: one resource; refused lines are reported and the others imported.
unittest {
  auto c = filled();
  auto csv = c.ports.exchange.exportData(acme, "texts", DataFormat.csv, admin);
  assert(csv.startsWith("id,projectId,name,") && csv.canFind("translation:de") && csv.canFind("Speichern"));
  auto r = c.ports.exchange.importData(acme, "texts", DataFormat.csv, csv.replace("Speichern", "Sichern"), true, admin);
  assert(r.updated == 5 && r.problems.length == 0);
  auto save = c.ports.texts.list(acme, admin).find!(x => x.name == "BUTTON_SAVE")[0];
  assert(translationFor(save.translations, "de").text == "Sichern" && translationFor(save.translations, "de").reviewed);
  assert(!translationFor(save.translations, "fr").reviewed, "only what differs is set");

  r = c.ports.exchange.importData(provider, "texts", DataFormat.csv, "projectId;name;sourceText;maxLength;translation:de\n"
      ~ "Webshop;X1;Yes;10;Ja\nWebshop;bad key;Yes;;\nNowhere;X2;Yes;;\nWebshop;X3;Yes;many;\n", false, admin);
  assert(r.created == 1 && r.problems.map!(p => p.row).array == [2UL, 3, 4]);
  auto x1 = c.ports.texts.list(provider, admin).find!(x => x.name == "X1")[0];
  assert(x1.maxLength == 10 && translationFor(x1.translations, "de").text == "Ja");
  assert(failsWith(TranslationErrorKind.invalid, () { c.ports.exchange.exportData(acme, "", DataFormat.csv, admin); }));
}

/// The behaviour every storage needs, and the data after a restart.
private void checkStorage(scope IDocumentStore delegate() @safe open) {
  auto store = open();
  store.put("c", "t", "a", Json(["v": Json(1), "text": Json("it's \"ü\" \0 😀")]));
  store.put("c", "t", "a", Json(["v": Json(639_000_000_000_000_001), "text": Json("it's \"ü\" \0 😀")]));
  store.put("c", "u", "a", Json(["v": Json(3)]));
  auto a = store.get("c", "t", "a");
  assert(a["v"].get!long == 639_000_000_000_000_001 && a["text"].get!string == "it's \"ü\" \0 😀");
  assert(store.count("c", "t") == 1 && store.all("c", "u").length == 1 && store.get("c", "t", "x").type == Json.Type.null_);
  assert(store.remove("c", "t", "a") && !store.remove("c", "t", "a") && store.count("c", "t") == 0);

  auto c = filled(store);
  auto before = translationsOf(c, acme);
  auto backup = c.ports.backups.create(provider, true, admin);
  c.ports.tenants.remove(provider, TenantEntryId("acme"), admin);
  assert(translationsOf(c, acme).length == 0);
  c.ports.backups.restore(provider, backup, admin);

  auto restarted = container(open());
  assert(translationsOf(restarted, acme) == before && canLogin(restarted, "acme password 1", "acme"));
  assert(restarted.ports.auditLog.list(provider).any!(e => e.eventType == "backup.restored"));
}

private void checkRollback(IDocumentStore store) {
  bool failed;
  try
    (cast(ITranslationUnitOfWork) store).batch(() {
      store.put("c", "t", "lost", Json.emptyObject);
      throw new Exception("boom");
    });
  catch (Exception e)
    failed = e.msg == "boom";
  assert(failed && store.get("c", "t", "lost").type == Json.Type.null_);
}

/// File and SQLite.
unittest {
  import std.file : exists, rmdirRecurse, tempDir;
  import std.path : buildPath;
  import std.uuid : randomUUID;

  auto dir = buildPath(tempDir, "uim-translation-" ~ randomUUID.toString);
  scope (exit)
    if (exists(dir))
      rmdirRecurse(dir);
  foreach (kind; ["file", "sqlite"]) {
    StorageSettings s;
    s.kind = kind;
    s.dataFile = buildPath(dir, "data.json");
    s.sqliteFile = buildPath(dir, "data.db");
    checkStorage(() => createDocumentStore(s));
    checkRollback(createDocumentStore(s));
  }
}

/// PostgreSQL and MongoDB, where available.
unittest {
  import std.process : environment;
  import std.stdio : writeln;

  StorageSettings s;
  s.mongoDatabase = "translation_test";
  s.postgresUrl = environment.get("TRANSLATION_TEST_POSTGRES_URL", "");
  s.mongoUri = environment.get("TRANSLATION_TEST_MONGO_URI", "");
  foreach (kind, url; ["postgres": s.postgresUrl, "mongodb": s.mongoUri]) {
    s.kind = kind;
    if (url.length == 0) {
      () @trusted { writeln("SKIPPED: storage ", kind, " (see scripts/test-storages.sh)"); }();
      continue;
    }
    checkStorage(() => createDocumentStore(s));
    if (kind == "postgres")
      checkRollback(createDocumentStore(s));
    () @trusted { writeln("tested: storage ", kind); }();
  }
}
