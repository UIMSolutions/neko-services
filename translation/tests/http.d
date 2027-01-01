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
      test(host, (c.httpEnabled ? "http://localhost:" : "https://localhost:") ~ host.port.to!string);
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
    assert(host.httpPort == 0 && host.httpsPort == host.port, "only HTTPS");
  });

  // both at once, with one state and with cookies that do not disturb each other
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key), "httpEnabled": Json(true), "httpsPort": Json(0)]),
    (TranslationHost host, string url) {
      assert(host.httpPort && host.httpsPort && host.httpPort != host.httpsPort);
      auto secure = new TranslationClient("https://localhost:" ~ host.httpsPort.to!string, ClientOptions(caFile: cert));
      secure.login("admin", adminPassword);
      secure.api.projects.create(Draft!ProjectInput().set!"name"("Shared").set!"targetLanguages"(["de"]));
      assert(loggedIn(url).api.projects.list.totalCount == 1);
      string cookies;
      requestHTTP(url ~ "/ui/login", (scope req) {}, (scope res) @trusted { cookies = res.headers.getAll("Set-Cookie").join("; "); res.dropBody(); });
      assert(cookies.canFind("th_csrf_http=") && !cookies.canFind("Secure"), cookies);
    });

  // a certificate that is not used
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key), "httpsEnabled": Json(false)]), (TranslationHost host, string url) {
    assert(url.startsWith("http://") && host.httpsPort == 0 && statusOfPage(url ~ "/health") == 200);
  });
}

version (unittest) {
  /// An answer as the SAP APIs give it.
  private struct Answer {
    int status;
    string body;
    string[string] headers;

    Json json() const @trusted {
      return parseJsonString(body);
    }
  }

  private Answer send(string url, string token, string method = "GET", string body = "", string type = "application/json",
    string accept = "") @trusted {
    import vibe.http.common : httpMethodFromString;
    import vibe.stream.operations : readAll;

    Answer a;
    requestHTTP(url, (scope req) {
      req.method = httpMethodFromString(method);
      if (token.length)
        req.headers["Authorization"] = "Bearer " ~ token;
      if (accept.length)
        req.headers["Accept"] = accept;
      if (body.length)
        req.writeBody(cast(const(ubyte)[]) body, type);
    }, (scope res) {
      a.status = res.statusCode;
      a.body = cast(string) res.bodyReader.readAll.idup;
      foreach (name; ["Location", "Source-Language", "Content-Type"])
        a.headers[name] = res.headers.get(name, "");
    });
    return a;
  }

  private string form(string name, string content, string[string] more = null, string type = "text/plain") {
    string s;
    foreach (k, v; more)
      s ~= "--XyZ\r\nContent-Disposition: form-data; name=\"" ~ k ~ "\"\r\n\r\n" ~ v ~ "\r\n";
    return s ~ "--XyZ\r\nContent-Disposition: form-data; name=\"file\"; filename=\"" ~ name ~ "\"\r\nContent-Type: " ~ type ~ "\r\n\r\n"
      ~ content ~ "\r\n--XyZ--\r\n";
  }

  private enum formType = "multipart/form-data; boundary=XyZ";
}

/// The API of the SAP Translation Hub for software.
unittest {
  served(config, (TranslationHost host, string url) {
    auto token = loggedIn(url).token;
    auto root = url ~ "/translationhub/api/v2";
    Answer call(string method, string path, string body = "", string type = "application/json") {
      return send(root ~ path, token, method, body, type);
    }

    long code(Answer a) {
      return a.json["error"]["code"].get!long;
    }

    assert(send(root ~ "/languages", "").status == 401);
    assert(call("GET", "/languages?search=bulg").json["languages"][0]["bcpcode"].get!string == "bg-BG");
    assert(call("GET", "/domains?onlyGroups=true").json["domains"].length == 8 && call("GET", "/texttypes").json["texttypes"].length > 20);

    auto a = call("POST", "/translate", `{"targetLanguages": ["de"], "units": [{"textType": "XBUT", "key": "K", "value": "Save"}]}`);
    auto unit = a.json["units"][0];
    assert(a.status == 200 && unit["key"].get!string == "K" && unit["translations"][0]["value"].get!string == "Speichern"
        && unit["translations"][0]["translationProvider"].get!long == 0, a.body);
    assert(call("POST", "/translate", `{"units": []}`).status == 400);
    assert(call("POST", "/translate", `{"targetLanguages": "de", "units": [{"value": "Save"}]}`).status == 400, "wrong type");

    a = call("POST", "/fileProjects", `{"name": "App", "sourceLanguage": "en", "targetLanguages": ["de"], "fileType": "PROPERTIES",
      "isReviewMandatory": true, "escapeNonAscii": true}`);
    assert(a.status == 201 && a.json["id"].get!long == 1 && a.json["fileType"].get!string == "PROPERTIES", a.body);
    assert(code(call("POST", "/fileProjects", `{"name": "B", "nonsense": 1}`)) == 1123);
    assert(code(call("GET", "/fileProjects/77")) == 1008 && call("GET", "/fileProjects").json.length == 1);
    assert(call("PUT", "/fileProjects/1", `{"name": "App 2"}`).json["name"].get!string == "App 2");
    assert(code(call("POST", "/fileProjects/1/executions", `{"operation": "PULL_TRANSLATE"}`)) == 1011);
    assert(code(call("POST", "/fileProjects/1/executions", `{"operation": "PULL_TRANSLATE_PUSH"}`)) == 99);
    assert(code(call("POST", "/fileProjects/1/files", form("a.json", "{}"), formType)) == 1127);
    a = call("POST", "/fileProjects/1/files", form("i18n.properties", "close=Close\nsave=Save\n", ["filePath": "src"]), formType);
    assert(a.status == 201 && a.json["pathToFile"].get!string == "src/i18n.properties", a.body);
    auto file = "/fileProjects/1/files/" ~ a.json["id"].toString;
    assert(code(call("GET", file ~ "/content")) == 1012 && code(call("GET", "/fileProjects/1/files/99/content")) == 1116);

    a = call("POST", file ~ "/executions", `{"operation": "PULL_TRANSLATE"}`);
    assert(a.status == 201 && a.json["status"].get!string == "CREATED" && !a.json["cancelled"].get!bool, a.body);
    auto execution = "/fileProjects/1/executions/" ~ a.json["id"].to!string.strip(`"`);
    assert(code(call("POST", "/fileProjects/1/executions", `{"operation": "PULL_TRANSLATE"}`)) == 1114);
    loggedIn(url).api.processJobs();
    a = call("GET", execution);
    assert(a.json["status"].get!string == "COMPLETED" && a.json["percentDone"].get!long == 100 && a.json["log"].length == 3, a.body);
    a = call("GET", file ~ "/translations?language=de");
    assert(a.json.length == 2 && a.json[0]["status"].get!string == "IN_REVIEW" && a.json[0]["targetLanguage"].get!string == "de", a.body);
    a = call("GET", "/fileProjects/1/files/content");
    assert(a.status == 200 && a.headers["Content-Type"] == "application/zip" && a.body.startsWith("PK")
        && a.body.canFind("src/i18n_de.properties"));
    () @trusted {
      import std.zip : ZipArchive;

      auto archive = new ZipArchive(a.body.representation.dup);
      assert((cast(string) archive.expand(archive.directory["src/i18n_de.properties"])).canFind(`Schlie\u00DFen`), "escaped");
    }();
    assert(call("DELETE", file).status == 204 && call("DELETE", "/fileProjects/1").status == 204);
    assert(call("GET", "/fileProjects").json.length == 0);
  });
}

/// The API of the SAP Translation Hub for documents.
unittest {
  served(config, (TranslationHost host, string url) {
    auto client = loggedIn(url);
    auto token = client.token;
    client.api.users.create(draftOf(UserInput(displayName: "Eve", email: "", language: "en", password: "eve password 1", roles: ["Translator"]), "eve"));
    auto eve = loggedIn(url, "", "eve", "eve password 1").token;
    auto root = url ~ "/document-translation/api/v1";
    auto jobs = root ~ "/translation/jobs";
    string code(Answer a) {
      return a.json["error"]["code"].get!string;
    }

    auto a = send(root ~ "/translation", token, "POST", `{"targetLanguage": "de-DE", "contentType": "text/html", "encoding": "plain",
      "data": "<p>Please save the changes before you cancel this.</p>"}`);
    assert(a.status == 200 && a.json["sourceLanguage"].get!string.startsWith("en") && a.json["data"].get!string.startsWith("<p>"), a.body);
    a = send(root ~ "/translation/?sourceLanguage=en-US&targetLanguage=de-DE", token, "POST", form("demo.txt", "Save"), formType);
    assert(a.status == 200 && a.body == "Speichern" && a.headers["Source-Language"] == "en-US", a.body);
    a = send(root ~ "/translation?sourceLanguage=en&targetLanguage=de", token, "POST", "Save", "text/plain", "application/json");
    assert(a.json["data"].get!string == "Speichern", a.body);
    assert(send(root ~ "/translation?targetLanguage=de", "", "POST", "Save", "text/plain").status == 401);
    a = send(root ~ "/translation?sourceLanguage=en&targetLanguage=de", token, "POST", "%PDF", "application/pdf");
    assert(a.status == 415 && code(a) == "UnsupportedInputFormat", a.body);
    a = send(root ~ "/translation?sourceLanguage=th&targetLanguage=de", token, "POST", "a".replicate(7001), "text/plain");
    assert(a.status == 413 && code(a) == "CodePointCountLimitExceeded", a.body);
    a = send(root ~ "/translation?sourceLanguage=en&targetLanguage=en", token, "POST", "Save", "text/plain");
    assert(a.status == 400 && code(a) == "UnsupportedLanguagePair", a.body);

    a = send(jobs ~ "?sourceLanguage=en&targetLanguage=de", token, "POST", form("demo.txt", "Save"), formType);
    assert(a.status == 202 && a.json["status"].get!string == "PENDING", a.body);
    auto job = jobs ~ "/" ~ a.json["id"].get!string;
    a = send(job ~ "/result", token);
    assert(a.status == 424 && code(a) == "TranslationTaskNotFinished");
    client.api.processJobs();
    a = send(job ~ "?enableRedirect=false", token);
    assert(a.status == 200 && a.json["status"].get!string == "DONE");
    a = send(job, token);
    assert(a.status == 303 && a.headers["Location"].endsWith("/result"));
    assert(send(job ~ "/result", token).body == "Speichern");
    assert(send(job, eve).status == 404 && send(jobs, eve).json["count"].get!long == 0, "documents belong to their user");
    a = send(jobs ~ "/?$top=1", token);
    assert(a.json["count"].get!long == 1 && a.json["value"][0]["sourceFilename"].get!string == "demo.txt"
        && a.json["value"][0]["sourceSize"].get!long == 4, a.body);
    assert(send(jobs ~ "/storageconsumption", token).json["usedBytes"].get!long == 13);
    assert(send(job, token, "DELETE").status == 200 && code(send(job, token)) == "ResourceNotFound");
    assert(send(root ~ "/languages", token).json["languages"][0]["to"].length > 20);
  });
}

/// Company MLTRs over REST, and the pages of files in the console.
unittest {
  served(config, (TranslationHost host, string url) {
    auto client = loggedIn(url);
    auto api = client.api;
    auto m = api.companyMltrs.create(draftOf(CompanyMltrInput("Own", "")));
    auto files = url ~ "/api/v1/translation/company-mltrs/" ~ m.id ~ "/files?name=own.xlf";
    enum xliff = `<xliff version="1.2"><file original="x" source-language="en" target-language="de" datatype="plaintext"><body>`
      ~ `<trans-unit id="1"><source>Shop floor</source><target>Fertigung</target></trans-unit></body></file></xliff>`;
    assert(send(files, client.token, "POST", xliff, "text/plain").status == 415);
    assert(send(files, client.token, "POST", xliff, "application/x-xliff+xml").status == 201);
    assert(api.activateMltr(m.id).unitCount == 1 && api.mltrFiles(m.id).items[0].targetLanguage == "de");
    api.removeMltrFile(m.id, api.mltrFiles(m.id).items[0].id);
    assert(api.companyMltrs.get(m.id).status == "draft");
  });
}
