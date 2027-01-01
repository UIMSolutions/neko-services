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
import uim.platform.custom_domain;

version (unittest):
@safe:

private enum adminPassword = "admin password 1";

private CustomDomainConfig config(Json[string] more = null) {
  Json[string] o = [
    "port": Json(0), "storage": Json("memory"), "jwtSecret": Json("0123456789abcdef0123456789abcdef"),
    "adminPassword": Json(adminPassword), "passwordIterations": Json(1000)
  ];
  foreach (k, v; more)
    o[k] = v;
  return loadCustomDomainConfig(o, "/nonexistent");
}

/// Runs a service and a test that calls it.
private void served(CustomDomainConfig c, void delegate(CustomDomainHost, string url) @safe test) @trusted {
  Throwable failure;
  auto host = new CustomDomainHost(c);
  host.container.audit.log = false;
  host.start();
  runTask(() nothrow {
    try {
      scope (exit)
        host.stop();
      test(host, c.scheme ~ "://localhost:" ~ host.port.to!string);
    } catch (Throwable t)
      failure = t;
    exitEventLoop();
  });
  runEventLoop();
  if (failure !is null)
    throw failure;
}

private CustomDomainClient loggedIn(string url, string tenant = "", string user = "admin", string password = adminPassword) {
  auto client = new CustomDomainClient(url, ClientOptions(tenant: tenant));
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
  served(config, (CustomDomainHost host, string url) {
    auto client = new CustomDomainClient(url, ClientOptions(language: "de"));
    assert(refusal(() { client.api.domains.list(); }) == 401);
    assert(refusal(() { client.login("admin", "wrong"); }) == 401);
    auto answer = client.login("admin", adminPassword);
    assert(answer.user.tenant == "default" && answer.user.scopes.canFind("Admin") && client.auth.me.authenticated);
    assert(client.auth.configuration.languages.canFind("ja"));
    auto api = client.api;

    auto tls = api.tlsConfigurations.create(Draft!TlsConfigurationInput().set!"name"("strict").set!"cipherSuites"(["TLS_AES_256_GCM_SHA384"]));
    assert(tls.http2Enabled && tls.cipherSuites.length == 1, "members that are not sent keep their default");
    auto shop = api.domains.create(Draft!CustomDomainInput().set!"domainName"("shop.example.com").set!"tlsConfigurationId"(tls.id));
    assert(shop.id.length && shop.status.length && shop.tlsConfigurationName == "strict" && shop.createdAt.endsWith("Z"));
    shop = api.domains.change(shop.id, Draft!CustomDomainInput().set!"isShared"(true));
    assert(shop.isShared && shop.tlsConfigurationId == tls.id, "a change touches only what is sent");
    assert(api.activateDomain(shop.id).status == "active" && api.deactivateDomain(shop.id).status != "active");
    auto key = api.keys.create(Draft!PrivateKeyInput().set!"subject"("CN=shop").set!"domains"(["shop.example.com"])
        .set!"algorithm"("ecdsaP256").set!"managed"(true));
    assert(key.managed && key.csrPem.length);
    auto crypto = new OpenSslCryptography;
    auto authority = crypto.generateKey("CN=CA", ["ca.example.com"], KeyAlgorithm.ecdsaP256);
    auto authorityPem = crypto.selfSign(authority, nowStdTime(), plusDays(nowStdTime(), 90));
    auto chain = crypto.sign(key.csrPem, authority.privateKeyPem, authorityPem, nowStdTime(), plusDays(nowStdTime(), 60)) ~ authorityPem;
    auto cert = api.certificates.create(Draft!CertificateInput().set!"name"("one").set!"keyId"(key.id).set!"certificatePem"(chain));
    assert(cert.validTo.length && cert.daysRemaining > 0);
    assert(api.activateCertificate(cert.id, ActivationBody(["shop.example.com"])).activatedDomains == ["shop.example.com"]);
    assert(api.domains.get(shop.id).certificateName == "one");
    auto successor = api.renewCertificate(cert.id);
    assert(successor.status == "pending" && successor.keyId != key.id && successor.name == "one");
    api.deactivateCertificate(cert.id);
    api.mappings.create(Draft!DomainMappingInput().set!"customDomainId"(shop.id).set!"customRoute"("shop.example.com")
        .set!"standardRoute"("shop.cfapps.example.com"));
    foreach (i; 0 .. 3)
      api.dnsRecords.create(Draft!DnsRecordInput().set!"customDomainId"(shop.id).set!"hostname"("h" ~ i.to!string ~ ".example.com")
          .set!"recordType"("cnameRecord").set!"value"("shop.cfapps.example.com"));

    auto page = api.dnsRecords.list("", "hostname desc", "", 2, 0);
    assert(page.totalCount == 3 && page.items.map!(r => r.hostname).array == ["h2.example.com", "h1.example.com"]);
    assert(api.dnsRecords.list("hostname eq 'h1.example.com'").items.length == 1);
    assert(refusal(() { api.dnsRecords.list("hostname near 'x'"); }) == 400 && refusal(() { api.domains.get("nope"); }) == 404);
    try {
      api.domains.create(Draft!CustomDomainInput().set!"domainName"("SHOP.example.com"));
      assert(false);
    } catch (RestException e)
      assert(e.status == 409 && errorText(e).canFind("shop.example.com") && !errorText(e).canFind("already"), "German: " ~ errorText(e));
    assert(api.statistics.dnsRecords == 3 && api.search("shop").totalCount > 0);
    cast(void) api.notifications;

    api.roles.create(draftOf(RoleInput("Auditor", "", ["Read"]), "Auditor"));
    auto user = api.users.create(draftOf(UserInput("Ada", "ada@example.com", "fr", "a long password 1", ["Auditor"]), "ada"));
    assert(user.id == "ada" && user.scopes == ["Read"] && !api.unlockUser("ada").temporarilyLocked);
    assert(api.logs.list("eventType eq 'user.created'").totalCount > 0 && api.logs.purge.entries == 0);

    // exchange in all formats
    foreach (format; [DataFormat.json, DataFormat.yaml, DataFormat.csv]) {
      auto text = client.exportData("dns-records", format);
      auto again = client.importData(text, format, "dns-records");
      assert(again.skipped == 3 && again.created == 0 && again.problems.length == 0, format.to!string ~ again.toJson.toString);
    }
    auto report = client.importData("domainName\nnew.example.com\nnot a name\n", DataFormat.csv, "domains");
    assert(report.created == 1 && report.problems.length == 1 && report.problems[0].row == 2);
    assert(refusal(() { client.importData("a: [", DataFormat.yaml); }) == 400);

    api.dnsRecords.remove(page.items[0].id);
    assert(refusal(() { api.dnsRecords.get(page.items[0].id); }) == 404);
  });
}

/// Nothing of one tenant reaches another one: records, settings, sessions, exports, backups.
unittest {
  served(config, (CustomDomainHost host, string url) {
    auto provider = loggedIn(url);
    foreach (t; ["acme", "zeta"])
      provider.api.tenants.create(Draft!TenantInput(t).set!"name"(t).set!"adminPassword"("tenant password 1"));
    auto acme = loggedIn(url, "acme", "admin", "tenant password 1");
    auto zeta = loggedIn(url, "zeta", "admin", "tenant password 1");
    auto own = acme.api.domains.create(Draft!CustomDomainInput().set!"domainName"("www.acme.example"));
    assert(own.tenantId == "acme");

    foreach (other; [zeta, provider]) {
      assert(other.api.domains.list.totalCount == 0 && refusal(() { other.api.domains.get(own.id); }) == 404);
      assert(refusal(() { other.api.domains.change(own.id, Draft!CustomDomainInput().set!"isShared"(true)); }) == 404);
      assert(refusal(() { other.api.domains.remove(own.id); }) == 404);
      assert(!other.exportData().canFind("www.acme.example") && other.api.search("acme.example").totalCount == 0);
    }
    // the tenant is that of the token, whatever a header says
    auto pretender = new CustomDomainClient(url, ClientOptions(token: zeta.token, tenant: "acme"));
    assert(pretender.api.domains.list.totalCount == 0 && pretender.auth.me.tenant == "zeta");
    assert(refusal(() { loggedIn(url, "zeta", "admin", adminPassword); }) == 401, "the password of another tenant");
    assert(refusal(() { acme.api.tenants.list(); }) == 403, "tenants belong to the provider");

    // settings
    acme.api.changeSettings(Draft!TenantSettingsInput().set!"defaultLanguage"("ja").set!"logRetentionDays"(90));
    assert(acme.api.settings.logRetentionDays == 90 && acme.api.settings.tenantId == "acme");
    assert(zeta.api.settings.logRetentionDays == 0 && provider.api.settings.defaultLanguage == "");
    assert(refusal(() { acme.api.changeSettings(Draft!TenantSettingsInput().set!"logRetentionDays"(-1)); }) == 400);
    assert(acme.api.users.create(draftOf(UserInput("B", "", "", "a long password 1", ["Viewer"]), "bea")).language == "ja");
    auto bea = loggedIn(url, "acme", "bea", "a long password 1");
    assert(bea.api.settings.defaultLanguage == "ja");
    assert(refusal(() { bea.api.changeSettings(Draft!TenantSettingsInput().set!"logRetentionDays"(1)); }) == 403);
    assert(refusal(() { bea.backup(); }) == 403);

    // a backup of a tenant holds and restores only this one
    auto saved = acme.backup();
    assert(saved.canFind("www.acme.example") && !saved.canFind("zeta"));
    assert(refusal(() { acme.backup(true); }) == 403);
    zeta.api.domains.create(Draft!CustomDomainInput().set!"domainName"("www.zeta.example"));
    acme.api.domains.remove(own.id);
    assert(acme.restore(saved).tenants == 1 && acme.api.domains.list.items[0].domainName == "www.acme.example");
    assert(acme.api.settings.logRetentionDays == 90 && zeta.api.domains.list.totalCount == 1);
    assert(refusal(() { zeta.restore(saved); }) >= 400 && zeta.api.domains.list.items[0].domainName == "www.zeta.example");

    // a suspended tenant loses its sessions at once
    provider.api.tenants.change("zeta", Draft!TenantInput().set!"status"("suspended"));
    assert(refusal(() { zeta.api.domains.list(); }) == 403 && acme.api.domains.list.totalCount == 1);
  });
}

/// Health checks, the headless mode, and the orderly end.
unittest {
  served(config(["mode": Json(serviceMode), "shutdownDelaySeconds": Json(1)]), (CustomDomainHost host, string url) {
    auto client = new CustomDomainClient(url);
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
  served(config, (CustomDomainHost host, string url) { assert(statusOfPage(url ~ "/ui/login") == 200 && statusOfPage(url ~ "/") == 302); });
}

/// HTTPS: the client only trusts known authorities and the right host name.
unittest {
  import std.file : mkdirRecurse, rmdirRecurse, tempDir;
  import std.path : buildPath;
  import std.process : execute;
  import std.stdio : writeln;
  import std.uuid : randomUUID;

  auto dir = (() @trusted => buildPath(tempDir, "uim-cd-" ~ randomUUID.toString))();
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
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key)]), (CustomDomainHost host, string url) {
    bool fails(string address, string ca) {
      try
        new CustomDomainClient(address, ClientOptions(caFile: ca)).login("admin", adminPassword);
      catch (RestException e)
        assert(false, "the client connected: " ~ e.msg);
      catch (Exception)
        return true;
      return false;
    }

    assert(!fails(url, cert), "the named authority is trusted");
    assert(fails(url, ""), "an unknown certificate is not");
    assert(fails(url.replace("localhost", "127.0.0.1"), cert), "nor is a certificate for another name");
    assert(host.httpsPort == host.port);
  });
  // both: each on its own port, with the same content
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key), "httpEnabled": Json(true), "httpsPort": Json(0)]),
    (CustomDomainHost host, string url) {
    assert(url.startsWith("http://") && host.httpsPort > 0 && host.httpsPort != host.port);
    loggedIn(url).api.domains.create(Draft!CustomDomainInput().set!"domainName"("both.example.com"));
    auto secure = new CustomDomainClient("https://localhost:" ~ host.httpsPort.to!string, ClientOptions(caFile: cert));
    secure.login("admin", adminPassword);
    assert(secure.api.domains.list.items[0].domainName == "both.example.com");
  });
  // HTTPS switched off, although there is a certificate
  served(config(["tlsCertFile": Json(cert), "tlsKeyFile": Json(key), "httpsEnabled": Json(false)]), (CustomDomainHost host, string url) {
    assert(url.startsWith("http://") && host.httpsPort == 0 && statusOfPage(url ~ "/health") == 200);
  });
}

/// The DNS client against a server of the test, and the check over HTTP. The first answer claims to be cut: TCP is asked.
unittest {
  import std.bitmanip : nativeToBigEndian;
  import vibe.core.net : listenTCP, listenUDP, NetworkAddress, TCPConnection;
  import vibe.core.stream : IOMode;

  // www.example.com CNAME app.<the domain of the question>, else: no such name
  static ubyte[] answerTo(const ubyte[] question, bool cut) {
    auto m = question.dup;
    auto known = question[13 .. 16] == "www".representation;
    m[2] = cut ? 0x83 : 0x81;
    m[3] = known ? 0x80 : 0x83;
    if (cut || !known)
      return m;
    m[7] = 1;
    return m ~ cast(ubyte[])[0xc0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, 6, 3, 'a', 'p', 'p', 0xc0, 16];
  }

  ushort port;
  size_t overTcp;
  auto tcp = (() @trusted => listenTCP(0, (TCPConnection c) @safe nothrow {
      try {
        ubyte[2] length;
        c.read(length[], IOMode.all);
        auto q = new ubyte[length[0] << 8 | length[1]];
        c.read(q, IOMode.all);
        auto a = answerTo(q, false);
        c.write(nativeToBigEndian(cast(ushort) a.length)[] ~ a);
        overTcp++;
      } catch (Exception) {
      }
    }, "127.0.0.1"))();
  scope (exit)
    tcp.stopListening();
  port = tcp.bindAddress.port;
  auto udp = listenUDP(port, "127.0.0.1");
  auto server = runTask(() nothrow @trusted {
    try
      while (true) {
        NetworkAddress from;
        auto q = udp.recv(new ubyte[512], &from);
        udp.send(answerTo(q, q[13 .. 16] == "www".representation), &from);
      }
    catch (Exception) { // the end of the test
    }
  });
  served(config(["dnsServer": Json("127.0.0.1:" ~ port.to!string)]), (CustomDomainHost host, string url) {
    scope (exit)
      server.interrupt();
    auto api = loggedIn(url).api;
    auto d = api.domains.create(Draft!CustomDomainInput().set!"domainName"("example.com"));
    string record(string name) {
      return api.dnsRecords.create(Draft!DnsRecordInput().set!"customDomainId"(d.id).set!"hostname"(name ~ ".example.com")
          .set!"value"("app.example.com")).id;
    }

    auto good = api.checkDnsRecord(record("www"));
    assert(good.validationStatus == "validated" && good.lastValidatedAt.length && good.domainName == "example.com");
    assert(overTcp == 1);
    assert(api.checkDnsRecord(record("nix")).validationStatus == "failed");
  });
}
