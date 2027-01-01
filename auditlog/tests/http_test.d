/// The typed REST client against a real server on a loopback port.
module tests.http_test;

import std.algorithm : canFind;
import std.conv : to;
import std.exception : collectException;
import tests.support;
import neko.services.auditlog;
import neko.services.auditlog.presentation.web;
import vibe.core.core : exitEventLoop, runEventLoop, runTask;
import vibe.http.client : HTTPClientRequest, requestHTTP;
import vibe.http.common : HTTPMethod;
import vibe.http.router : URLRouter;
import vibe.stream.operations : readAllUTF8;
import vibe.web.common : RestException;

private struct Answer {
  int status;
  string text;
  string[string] headers;
}

private Answer call(HTTPMethod method, string url, string[string] headers = null, string content = "") {
  Answer a;
  requestHTTP(url, (scope HTTPClientRequest req) {
    req.method = method;
    foreach (k, v; headers)
      req.headers[k] = v;
    if (content.length)
      req.writeBody(cast(const ubyte[]) content, headers.get("Content-Type", "application/x-www-form-urlencoded"));
  }, (scope res) {
    a.status = res.statusCode;
    foreach (k, v; res.headers.byKeyValue)
      a.headers[k] = v;
    a.text = res.bodyReader.readAllUTF8;
  });
  return a;
}

private int statusOfCall(E)(lazy E expression) {
  auto e = collectException!RestException(expression);
  return e is null ? 200 : e.status;
}

/// Runs a test inside the event loop and hands its failure back.
private void inEventLoop(void delegate() test) {
  Throwable failure;
  runTask(() nothrow {
    try
      test();
    catch (Throwable t)
      failure = t;
    exitEventLoop();
  });
  runEventLoop();
  if (failure !is null)
    throw failure;
}

private string startServer(Container c, AuditLogConfig config, string localToken = "") {
  auto pages = new WebPages(c.ports, config, "server", localToken);
  HttpSetup setup;
  setup.ports = c.ports;
  setup.verifier = c.tokenVerifier;
  setup.config = config;
  setup.localToken = localToken;
  setup.addPages = (URLRouter r) @safe { pages.registerRoutes(r); };
  return "http://127.0.0.1:" ~ new HttpServer(setup).port.to!string;
}

unittest { // REST client
  inEventLoop({
    auto url = startServer(testContainer(testConfig()), testConfig());
    auto client = new AuditLogClient(url);
    assert(statusOfCall(client.api.listLogs()) == 401);
    assert(statusOfCall(client.login("default", "admin", "wrong")) == 401);
    client.login("default", "admin", adminPassword);
    assert(client.api.me.permissions.canFind("tenants.manage"));
    assert(client.api.listSecurityEvents.items.all!(e => e.ipAddress == "127.0.0.1")); // both logins, no port

    LogRecord entry;
    entry.category = "configuration";
    entry.message = "typed";
    entry.attributes = [AttributeRecord("a", "1", "2")];
    auto id = client.api.writeLog(entry).id;
    auto back = client.api.getLog(id);
    assert(back.message == "typed" && back.attributes.length == 1 && back.timestamp.length);
    assert(client.api.listLogs("configuration").items.length == 1);
    assert(client.api.listLogs("dataAccess").items.length == 0);
    assert(statusOfCall(client.api.listLogs("nonsense")) == 400);
    assert(statusOfCall(client.api.listLogs("", "yesterday")) == 400);
    assert(statusOfCall(client.api.getLog("nothing")) == 404);

    client.language = "fr";
    auto e = collectException!RestException(client.api.getLog("nothing"));
    assert(e.msg == "Entrée du journal d'audit introuvable", e.msg);

    PolicyRecord policy;
    policy.name = "short";
    policy.retentionDays = 30;
    policy.isDefault = true;
    auto policyId = client.api.createPolicy(policy).id;
    assert(client.api.enforceRetention.retentionDays == 30);
    client.api.deletePolicy(policyId);
    assert(client.api.listPolicies.totalCount == 0);

    auto settings = client.api.getConfig;
    settings.minimumSeverity = "error";
    client.api.saveConfig(settings);
    assert(client.api.getConfig.minimumSeverity == "error");
    assert(statusOfCall(client.api.writeLog(entry)) == 400);

    SecurityRecord s;
    s.eventType = "login";
    AccessRecord a;
    a.dataSubject = "x";
    settings.minimumSeverity = "info";
    client.api.saveConfig(settings);
    client.api.writeSecurityEvent(s);
    client.api.writeDataAccess(a);
    assert(client.api.listDataAccess.totalCount == 1);
    assert(client.api.statistics.dataAccessLogs == 1);

    auto exportId = client.api.createExport(ExportRequest("csv")).id;
    assert(client.api.downloadExport(exportId).content.canFind("typed"));
    client.api.deleteExport(exportId);
    assert(client.api.exportData("audit_logs", "yaml").content.canFind("typed"));
    client.api.restoreBackup(client.api.createBackup);
    assert(client.api.listLogs("configuration").items.length >= 1);

    client.api.createRole(RoleRecord("reader", "", ["logs.read"]));
    UserRecord user;
    user.userName = "otto";
    user.password = "otto-password";
    user.roles = ["reader"];
    client.api.createUser(user);
    auto otto = new AuditLogClient(url);
    otto.login("default", "otto", "otto-password");
    otto.api.listLogs();
    assert(statusOfCall(otto.api.writeLog(entry)) == 403);
    assert(statusOfCall(otto.api.createBackup) == 403);
    assert(statusOfCall(otto.api.listTenants) == 403);

    client.logout();
    assert(statusOfCall(client.api.me) == 401);
  });
}

unittest { // pages, cookies, cross-site requests, headers
  inEventLoop({
    auto url = startServer(testContainer(testConfig()), testConfig());
    assert(call(HTTPMethod.GET, url ~ "/health/live").status == 200);
    assert(call(HTTPMethod.GET, url ~ "/health/ready").status == 200);
    auto anonymous = call(HTTPMethod.GET, url ~ "/logs");
    assert(anonymous.status == 303 && anonymous.headers["Location"].canFind("/login"));

    auto form = "tenant=default&userName=admin&password=" ~ adminPassword;
    assert(call(HTTPMethod.POST, url ~ "/login", null, form).status == 403); // as another site would send it
    auto login = call(HTTPMethod.POST, url ~ "/login", ["HX-Request": "true"], form);
    assert(login.status == 200 && login.headers["HX-Redirect"] == "/");
    auto cookie = login.headers["Set-Cookie"];
    assert(cookie.canFind("HttpOnly") && cookie.canFind("SameSite=Lax"), cookie);
    cookie = cookie.split(";")[0];

    foreach (path; ["/", "/logs", "/security-events", "/data-access", "/config-changes", "/retention", "/settings",
        "/data", "/users", "/tenants", "/profile"]) {
      auto page = call(HTTPMethod.GET, url ~ path, ["Cookie": cookie, "Accept-Language": "ja"]);
      assert(page.status == 200, path);
      assert(page.text.canFind(`lang="ja"`) && page.text.canFind("監査ログ"), path);
      assert(page.headers["Content-Security-Policy"].canFind("default-src 'self'"));
    }
    assert(call(HTTPMethod.POST, url ~ "/retention", ["Cookie": cookie], "name=x&retentionDays=1").status == 403);
    auto saved = call(HTTPMethod.POST, url ~ "/retention", ["Cookie": cookie, "HX-Request": "true"],
      "name=%3Cscript%3Ealert(1)%3C%2Fscript%3E&retentionDays=7");
    assert(saved.status == 200 && !saved.text.canFind("<html"), saved.text);
    assert(saved.text.canFind("&lt;script") && !saved.text.canFind("<script>alert"));
    auto wrong = call(HTTPMethod.POST, url ~ "/retention", ["Cookie": cookie, "HX-Request": "true"], "name=x&retentionDays=abc");
    assert(wrong.status == 400 && wrong.headers["HX-Retarget"] == "#messages");
  });
}

unittest { // trusted headers only if configured; the desktop needs its token
  inEventLoop({
    auto headers = ["X-Tenant-Id": "default", "X-User-Id": "proxy"];
    auto config = testConfig();
    assert(call(HTTPMethod.GET, startServer(testContainer(config), config) ~ "/api/v1/auditlog", headers).status == 401);

    config.authMode = AuthMode.headers;
    auto url = startServer(testContainer(config), config);
    assert(call(HTTPMethod.GET, url ~ "/api/v1/auditlog", headers).status == 200);
    headers["X-Tenant-Id"] = "../x";
    assert(call(HTTPMethod.GET, url ~ "/api/v1/auditlog", headers).status == 401);

    config.authMode = AuthMode.local;
    url = startServer(testContainer(config), config, "secret-token");
    assert(call(HTTPMethod.GET, url ~ "/").status == 401);
    assert(call(HTTPMethod.GET, url ~ "/desktop/start?token=wrong").status == 401);
    auto start = call(HTTPMethod.GET, url ~ "/desktop/start?token=secret-token");
    assert(start.status == 303);
    assert(call(HTTPMethod.GET, url ~ "/", ["Cookie": start.headers["Set-Cookie"].split(";")[0]]).status == 200);
  });
}

unittest { // JWT: real signatures, and the usual forgeries
  import std.base64 : Base64URLNoPadding;
  import std.datetime.systime : Clock;
  import std.file : readText, write;
  import std.path : buildPath;
  import std.process : execute;

  auto dir = TestDirectory.create();
  auto key = buildPath(dir.path, "key.pem"), pub = buildPath(dir.path, "pub.pem");
  if (execute(["openssl", "genrsa", "-out", key, "2048"]).status != 0)
    assert(false, "the openssl program is needed for this test");
  execute(["openssl", "rsa", "-in", key, "-pubout", "-out", pub]);

  string token(string header, string claims) {
    string part(string s) {
      return Base64URLNoPadding.encode(cast(const ubyte[]) s).idup;
    }

    auto signed = part(header) ~ "." ~ part(claims);
    auto input = buildPath(dir.path, "in"), output = buildPath(dir.path, "sig");
    write(input, signed);
    execute(["openssl", "dgst", "-sha256", "-sign", key, "-out", output, input]);
    import std.file : read;

    return signed ~ "." ~ Base64URLNoPadding.encode(cast(const ubyte[]) read(output)).idup;
  }

  enum rs256 = `{"alg":"RS256"}`;
  auto now = Clock.currTime.toUnixTime;
  string claims(long exp, string aud = "app") {
    return `{"zid":"acme","user_name":"jane","user_id":"u1","aud":["` ~ aud ~ `"],"scope":["app!t1.AuditViewer"],"exp":`
      ~ exp.to!string ~ `}`;
  }

  auto verifier = new JwtVerifier(readText(pub).replace("\n", ""), "", "app"); // as in VCAP_SERVICES
  auto good = token(rs256, claims(now + 600));
  auto identity = verifier.verify(good);
  assert(identity.tenant == "acme" && identity.userId == "u1");
  auto caller = testContainer(testConfig()).ports.authenticate.resolve(identity);
  assert(caller.may(Permission.logsRead) && !caller.may(Permission.logsWrite));

  bool rejected(string t) {
    return collectException!AuthenticationRequiredException(verifier.verify(t)) !is null;
  }

  assert(rejected(token(rs256, claims(now - 600))));
  assert(rejected(token(rs256, claims(now + 600, "other"))));
  assert(rejected(token(`{"alg":"none"}`, claims(now + 600))));
  assert(rejected(token(`{"alg":"HS256"}`, claims(now + 600))));
  auto parts = good.split(".");
  assert(rejected(parts[0] ~ "." ~ Base64URLNoPadding.encode(cast(const ubyte[]) claims(now + 9999)).idup ~ "." ~ parts[2]));
  assert(rejected("a.b.c") && rejected(""));
}
