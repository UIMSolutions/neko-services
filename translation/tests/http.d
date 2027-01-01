/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The running service over HTTP, called with the typed client: the REST contract, the isolation of
/// tenants and sessions, tenant-aware backups, health checks, the end of the service, and HTTPS.
module tests.http;

import vibe.core.core : exitEventLoop, runEventLoop, runTask, sleep;
import vibe.http.client : requestHTTP;
import vibe.stream.operations : readAllUTF8;
import vibe.web.common : RestException;
import uim.platform.translation;

version (unittest):
@safe:

private enum adminPassword = "admin password 1";

private TranslationConfig config(Json[string] more = null) {
  Json[string] o = [
    "port": Json(0), "storage": Json("memory"), "jwtSecret": Json("0123456789abcdef0123456789abcdef"),
    "adminPassword": Json(adminPassword), "passwordIterations": Json(1000)
  ];
  foreach (k, v; more)
    o[k] = v;
  return loadTranslationConfig(o, "/nonexistent");
}

/// Runs a service and a test that calls it.
private void served(TranslationConfig c, void delegate(TranslationHost, string url) @safe test) @trusted {
  Throwable failure;
  auto host = new TranslationHost(c);
  host.container.audit.log = false;
  host.start();
  runTask(() nothrow {
    try {
      scope (exit)
        host.stop();
      test(host, (c.usesTls ? "https://localhost:" : "http://localhost:") ~ host.port.to!string);
    } catch (Throwable t)
      failure = t;
    exitEventLoop();
  });
  runEventLoop();
  if (failure !is null)
    throw failure;
}

private TranslationClient loggedIn(string url, string tenant = "", string user = "admin", string password = adminPassword) {
  auto client = new TranslationClient(url, ClientOptions(tenant: tenant));
  client.login(user, password);
  return client;
}

private int refusal(scope void delegate() @safe dg) {
  try
    dg();
  catch (RestException e)
    return e.status;
  return 0;
}

private int statusOfPage(string url) {
  int status;
  requestHTTP(url, (scope req) {}, (scope res) { status = res.statusCode; res.dropBody(); });
  return status;
}

/// The typed interface and the server agree: every resource, actions, files.
unittest {
  served(config, (TranslationHost host, string url) {
    auto client = new TranslationClient(url, ClientOptions(language: "de"));
    assert(refusal(() { client.api.domains.list(); }) == 401);
    assert(refusal(() { client.login("admin", "wrong"); }) == 401);
    auto answer = client.login("admin", adminPassword);
    assert(answer.user.tenant == "default" && answer.user.scopes.canFind("Admin") && client.auth.me.authenticated);
    assert(client.auth.configuration.languages.canFind("ja"));
    auto api = client.api;

    auto shop = api.projects.create(Draft!ProjectInput().set!"name"("Shop").set!"targetLanguages"(["de", "fr"]));
    assert(shop.id.length && shop.status == "draft" && shop.sourceLanguage == "en" && shop.createdAt.endsWith("Z"),
      "members that are not sent keep their default");
    shop = api.projects.change(shop.id, Draft!ProjectInput().set!"description"("Web"));
    assert(shop.description == "Web" && shop.targetLanguages == ["de", "fr"], "a change touches only what is sent");
    auto term = api.glossaries.create(draftOf(GlossaryEntryInput("en", "de", "invoice", "Faktura", "", "", true)));
    assert(term.mandatory && term.name.canFind("invoice"));
    foreach (i; 0 .. 3)
      api.texts.create(Draft!ProjectTextInput().set!"projectId"("Shop").set!"name"("T" ~ i.to!string).set!"sourceText"("The invoice"));
    assert(api.activateProject(shop.id).status == "active" && api.projects.get(shop.id).textCount == 3);
    shop = api.translateProject(shop.id);
    assert(shop.completionPercent == 100 && shop.status == "completed");

    auto page = api.texts.list("", "name desc", "", 2, 0);
    assert(page.totalCount == 3 && page.items.map!(r => r.name).array == ["T2", "T1"] && page.items[0].projectName == "Shop");
    auto text = api.texts.list("name eq 'T1'").items[0];
    assert(text.translation("de").canFind("Faktura") && text.translations.length == 2 && !text.translations[0].reviewed);
    text = api.setTranslation(text.id, "de", "Die Faktura");
    assert(text.translation("de") == "Die Faktura" && api.reviewText(text.id, "fr").status == "reviewed");
    assert(api.translateText(text.id).translation("fr").length);
    assert(refusal(() { api.texts.list("name near 'x'"); }) == 400 && refusal(() { api.texts.get("nope"); }) == 404);
    assert(refusal(() { api.reopenProject(shop.id); }) == 409 && api.archiveProject(shop.id).status == "archived");
    assert(refusal(() { api.translateText(text.id); }) == 409 && api.reopenProject(shop.id).status == "completed");
    try {
      api.projects.create(Draft!ProjectInput().set!"name"("Shop").set!"targetLanguages"(["de"]));
      assert(false);
    } catch (RestException e)
      assert(e.status == 409 && errorText(e).canFind("Shop") && !errorText(e).canFind("already"), "German: " ~ errorText(e));

    // without a project
    auto now = api.translate(TextsBody("en", "de", ["Save", "invoice"]));
    assert(now.count == 2 && now.translations[1].translatedText.canFind("Faktura") && now.provider == "machineMt");
    assert(refusal(() { api.translate(TextsBody("en", "xx", ["Save"])); }) == 400);
    auto document = api.translateDocument(DocumentBody("en", "de", `{"b": "invoice", "a": 1.50}`, "application/json"));
    assert(document.translatedContent.startsWith(`{"b": "`) && document.translatedContent.canFind("Faktura")
        && document.translatedContent.endsWith(`"a": 1.50}`), document.translatedContent);

    auto job = api.jobs.create(draftOf(JobInput("document", "", "en", "de", "", "", "text/plain", "The invoice")));
    assert(job.status == "pending" && api.cancelJob(job.id).status == "cancelled" && api.retryJob(job.id).status == "pending");
    job = api.processJob(job.id);
    assert(job.status == "completed" && job.translatedContent.canFind("Faktura") && api.processJobs(5).processed == 0);

    assert(api.languages.list("", 200).items.any!(l => l.id == "ja") && api.domains.get("FI").name.length);
    assert(api.textTypes.list.items.length > 3 && api.providers.list.items.any!(p => p.id == "machineMt" && p.available));
    auto figures = api.statistics;
    assert(figures.texts == 3 && figures.projects == 1 && figures.targetLanguages == ["de", "fr"] && api.search("shop").totalCount > 0);
    cast(void) api.notifications;

    api.roles.create(draftOf(RoleInput("Auditor", "", ["Read"]), "Auditor"));
    auto user = api.users.create(draftOf(UserInput("Ada", "ada@example.com", "fr", "a long password 1", ["Auditor"]), "ada"));
    assert(user.id == "ada" && user.scopes == ["Read"] && !api.unlockUser("ada").temporarilyLocked);
    assert(api.logs.list("eventType eq 'user.created'").totalCount > 0 && api.logs.purge.entries == 0);

    // exchange in all formats: nothing gets lost
    auto before = api.texts.list("", "name").items;
    foreach (format; [DataFormat.json, DataFormat.yaml, DataFormat.csv]) {
      auto file = client.exportData("texts", format);
      auto again = client.importData(file, format, "texts");
      assert(again.skipped == 3 && again.created == 0 && again.problems.length == 0, format.to!string ~ again.toJson.toString);
      foreach (t; before)
        api.texts.remove(t.id);
      again = client.importData(file, format, "texts");
      assert(again.created == 3 && again.problems.length == 0, format.to!string ~ again.toJson.toString);
      foreach (i, t; api.texts.list("", "name").items) {
        assert(t.id == before[i].id && t.translation("de") == before[i].translation("de") && t.status == (format == DataFormat.csv
            ? "reviewed" : before[i].status), format.to!string);
        if (format != DataFormat.csv)
          assert(t.translations.map!(x => x.toJson.toString).array == before[i].translations.map!(x => x.toJson.toString).array);
      }
    }
    auto report = client.importData("name,targetLanguages\nNew,de\nWrong,xx\n", DataFormat.csv, "projects");
    assert(report.created == 1 && report.problems.length == 1 && report.problems[0].row == 2);
    assert(refusal(() { client.importData("a: [", DataFormat.yaml); }) == 400);

    api.texts.remove(before[0].id);
    assert(refusal(() { api.texts.get(before[0].id); }) == 404);
  });
}

/// Nothing of one tenant reaches another one: records, settings, sessions, exports, backups.
unittest {
  served(config, (TranslationHost host, string url) {
    auto provider = loggedIn(url);
    foreach (t; ["acme", "zeta"])
      provider.api.tenants.create(Draft!TenantInput(t).set!"name"(t).set!"adminPassword"("tenant password 1"));
    auto acme = loggedIn(url, "acme", "admin", "tenant password 1");
    auto zeta = loggedIn(url, "zeta", "admin", "tenant password 1");
    auto own = acme.api.projects.create(Draft!ProjectInput().set!"name"("acme project").set!"targetLanguages"(["de"]));
    assert(own.tenantId == "acme");

    foreach (other; [zeta, provider]) {
      assert(other.api.projects.list.totalCount == 0 && refusal(() { other.api.projects.get(own.id); }) == 404);
      assert(refusal(() { other.api.projects.change(own.id, Draft!ProjectInput().set!"description"("mine")); }) == 404);
      assert(refusal(() { other.api.projects.remove(own.id); }) == 404);
      assert(!other.exportData().canFind("acme project") && other.api.search("acme project").totalCount == 0);
    }
    // the tenant is that of the token, whatever a header says
    auto pretender = new TranslationClient(url, ClientOptions(token: zeta.token, tenant: "acme"));
    assert(pretender.api.projects.list.totalCount == 0 && pretender.auth.me.tenant == "zeta");
    assert(refusal(() { loggedIn(url, "zeta", "admin", adminPassword); }) == 401, "the password of another tenant");
    assert(refusal(() { acme.api.tenants.list(); }) == 403, "tenants belong to the provider");

    // settings
    acme.api.changeSettings(Draft!TenantSettingsInput().set!"defaultLanguage"("ja").set!"logRetentionDays"(90));
    assert(acme.api.settings.logRetentionDays == 90 && acme.api.settings.tenantId == "acme");
    assert(zeta.api.settings.logRetentionDays == 0 && provider.api.settings.defaultLanguage == "");
    assert(refusal(() { acme.api.changeSettings(Draft!TenantSettingsInput().set!"logRetentionDays"(-1)); }) == 400);
    acme.api.changeSettings(Draft!TenantSettingsInput().set!"defaultProvider"("companyMltr"));
    auto request = TextsBody("en", "de", ["Save"]);
    assert(acme.api.translate(request).provider == "companyMltr" && zeta.api.translate(request).provider == "machineMt");
    assert(refusal(() { acme.api.changeSettings(Draft!TenantSettingsInput().set!"defaultProvider"("nobody")); }) == 400);
    acme.api.glossaries.create(draftOf(GlossaryEntryInput("en", "de", "Save", "Acme-Sichern", "", "", true)));
    assert(acme.api.translate(request).translations[0].translatedText == "Acme-Sichern"
        && zeta.api.translate(request).translations[0].translatedText != "Acme-Sichern", "the glossary of another tenant");
    assert(acme.api.users.create(draftOf(UserInput("B", "", "", "a long password 1", ["Viewer"]), "bea")).language == "ja");
    auto bea = loggedIn(url, "acme", "bea", "a long password 1");
    assert(bea.api.settings.defaultLanguage == "ja");
    assert(refusal(() { bea.api.changeSettings(Draft!TenantSettingsInput().set!"logRetentionDays"(1)); }) == 403);
    assert(refusal(() { bea.backup(); }) == 403);

    // a backup of a tenant holds and restores only this one
    auto saved = acme.backup();
    assert(saved.canFind("acme project") && !saved.canFind("zeta"));
    assert(refusal(() { acme.backup(true); }) == 403);
    zeta.api.projects.create(Draft!ProjectInput().set!"name"("zeta project").set!"targetLanguages"(["de"]));
    acme.api.projects.remove(own.id);
    assert(acme.restore(saved).tenants == 1 && acme.api.projects.list.items[0].name == "acme project");
    assert(acme.api.settings.logRetentionDays == 90 && zeta.api.projects.list.totalCount == 1);
    assert(refusal(() { zeta.restore(saved); }) >= 400 && zeta.api.projects.list.items[0].name == "zeta project");

    // a suspended tenant loses its sessions at once
    provider.api.tenants.change("zeta", Draft!TenantInput().set!"status"("suspended"));
    assert(refusal(() { zeta.api.projects.list(); }) == 403 && acme.api.projects.list.totalCount == 1);
  });
}

/// Health checks, the headless mode, and the orderly end.
unittest {
  served(config(["mode": Json(serviceMode), "shutdownDelaySeconds": Json(1)]), (TranslationHost host, string url) {
    auto client = new TranslationClient(url);
    auto h = client.health;
    assert(h.status == "UP" && h.mode == "service" && h.components["storage"].status == "UP" && h.components["storage"].kind == "memory");
    assert(client.health("live").status == "UP" && client.health("ready").status == "UP");
    assert(statusOfPage(url ~ "/ui") == 404 && statusOfPage(url ~ "/ui/login") == 404 && statusOfPage(url ~ "/health") == 200);

    bool ended;
    runTask(() nothrow {
      try
        host.stop();
      catch (Exception) {
      }
      ended = true;
    });
    sleep(dur!"msecs"(100));
    assert(!ended && client.health("ready").status == "DOWN" && client.health("live").status == "UP");
    client.login("admin", adminPassword); // still answers during the delay
    sleep(dur!"msecs"(1200));
    assert(ended);
    bool refused;
    try
      client.health;
    catch (Exception)
      refused = true;
    assert(refused, "no new connections");
  });
  served(config, (TranslationHost host, string url) { assert(statusOfPage(url ~ "/ui/login") == 200 && statusOfPage(url ~ "/") == 302); });
}

/// HTTPS: the client only trusts known authorities and the right host name.
unittest {
  import std.file : mkdirRecurse, rmdirRecurse, tempDir;
  import std.path : buildPath;
  import std.process : execute;
  import std.stdio : writeln;
  import std.uuid : randomUUID;

  auto dir = (() @trusted => buildPath(tempDir, "uim-th-" ~ randomUUID.toString))();
  (() @trusted => mkdirRecurse(dir))();
  scope (exit)
    (() @trusted => rmdirRecurse(dir))();
  auto cert = buildPath(dir, "c.pem"), key = buildPath(dir, "k.pem");
  auto made = () @trusted {
    try
      return execute(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", cert, "-days", "2", "-subj",
          "/CN=localhost", "-addext", "subjectAltName=DNS:localhost"]).status == 0;
    catch (Exception)
      return false;
  }();
  if (!made) {
    (() @trusted => writeln("SKIPPED: HTTPS (no openssl program)"))();
    return;
  }
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key)]), (TranslationHost host, string url) {
    bool fails(string address, string ca) {
      try
        new TranslationClient(address, ClientOptions(caFile: ca)).login("admin", adminPassword);
      catch (RestException e)
        assert(false, "the client connected: " ~ e.msg);
      catch (Exception)
        return true;
      return false;
    }

    assert(!fails(url, cert), "the named authority is trusted");
    assert(fails(url, ""), "an unknown certificate is not");
    assert(fails(url.replace("localhost", "127.0.0.1"), cert), "nor is a certificate for another name");
  });
}
