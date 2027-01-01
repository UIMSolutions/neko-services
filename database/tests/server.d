/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The whole service over HTTP, as server.d starts it, called with the typed client: health, tenants that see nothing of
/// each other, import and export, backups, languages, and the protection of the web console.
module tests.server;

version (unittest):

import neko.services.database;
import neko.services.database.composition.host : DatabaseHost;
import neko.services.database.testing : runInEventLoop;
import std.exception : collectException;
import vibe.http.client : HTTPClientRequest, HTTPClientResponse, requestHTTP;
import vibe.web.common : RestException;

private enum password = "correct-horse-test1";

private struct Reply {
    int status;
    string text, location, cookie, cookies, csp;
}

private Reply send(string url, HTTPMethod method = HTTPMethod.GET, string form = "", string[string] headers = null,
        string mime = "application/x-www-form-urlencoded") @safe {
    Reply r;
    requestHTTP(url, (scope HTTPClientRequest req) {
        req.method = method;
        foreach (k, v; headers)
            req.headers[k] = v;
        if (method != HTTPMethod.GET)
            req.writeBody(cast(const(ubyte)[]) form, mime);
    }, (scope HTTPClientResponse res) {
        r.status = res.statusCode;
        r.location = res.headers.get("Location", "");
        r.csp = res.headers.get("Content-Security-Policy", "");
        if (auto c = "hdb_session" in res.cookies)
            r.cookie = c.value;
        foreach (c; res.cookies.byKeyValue)
            r.cookies ~= (r.cookies.length ? "; " : "") ~ c.key ~ "=" ~ c.value.value;
        r.text = res.bodyReader.readAllUTF8();
    });
    return r;
}

private int statusOf(void delegate() @safe call) @safe {
    auto e = collectException!RestException(call());
    return e is null ? 200 : e.status;
}

unittest {
    DatabaseConfig config;
    config.port = 0;
    config.storage = "memory";
    config.adminPassword = config.systemAdminPassword = password;
    config.shutdownDelaySeconds = 0;

    auto failure = runInEventLoop({
        auto host = new DatabaseHost(config);
        host.start();
        auto url = "http://127.0.0.1:" ~ host.port.to!string;

        // Health needs no login
        auto anonymous = new HdbClient(url);
        foreach (probe; ["", "live", "ready"])
            assert(anonymous.health(probe).up);
        assert(anonymous.health.storage == "memory" && anonymous.health.mode == "multi");
        assert(statusOf({ anonymous.tables.list(); }) == 401);
        assert(statusOf({ anonymous.login("", "admin", "wrong-password-1"); }) == 401);

        // Two tenants, the same names
        auto system = new HdbClient(url);
        system.login("system", "sysadmin", password);
        foreach (t; ["a", "b"])
            system.tenants.create(t, "boss", "correct-horse-" ~ t ~ "1234");
        auto a = new HdbClient(url), b = new HdbClient(url);
        assert(a.login("a", "boss", "correct-horse-a1234").tenant == "a");
        b.login("b", "boss", "correct-horse-b1234");
        assert(statusOf({ (new HdbClient(url)).login("b", "boss", "correct-horse-a1234"); }) == 401);
        assert(statusOf({ system.tables.list(); }) == 403);
        assert(statusOf({ a.tenants.list(); }) == 403);

        // REST and OData must see the same checkpoint through the same tenant grants.
        Reply model(HdbClient client, string path, string body = "") {
            return send(url ~ path, body.length ? HTTPMethod.POST : HTTPMethod.GET, body,
                ["Authorization": "Bearer " ~ client.token], "application/json");
        }
        Reply change(HdbClient client, string path, HTTPMethod method, string body = "") {
            return send(url ~ path, method, body, ["Authorization": "Bearer " ~ client.token], "application/json");
        }
        enum rest = "/api/v1/models/";
        enum cloud = "/odata/v4/cloud/";
        enum entry = `{"id":"k","value":"only-a"}`;
        assert(send(url ~ rest ~ "keys").status == 401);
        assert(send(url ~ cloud ~ "ModelKeys").status == 401);
        assert(model(system, rest ~ "keys").status == 403);
        assert(!model(system, cloud ~ "$metadata").text.canFind("ModelKeys"));
        a.users.create("modelreader", "reader-test-12345", "viewer");
        auto reader = new HdbClient(url);
        reader.login("a", "modelreader", "reader-test-12345");
        assert(model(reader, rest ~ "keys").status == 403);
        assert(model(reader, rest ~ "keys", entry).status == 403);
        assert(!model(reader, cloud ~ "$metadata").text.canFind("ModelKeys"));
        assert(model(reader, cloud ~ "ModelKeys").status == 404);
        assert(model(a, cloud ~ "$metadata").text.canFind("ModelSeries"));
        assert(model(a, rest ~ "keys", entry).status == 201);
        assert(model(a, cloud ~ "ModelKeys", entry).status == 409);
        assert(model(a, cloud ~ "ModelKeys('k')").text.canFind("only-a"));
        assert(model(b, cloud ~ "ModelKeys('k')").status == 404);
        assert(model(b, rest ~ "keys").status == 200 && !model(b, rest ~ "keys").text.canFind("only-a"));
        assert(model(b, rest ~ "keys", `{"id":"z","value":"bad","tenant":"a"}`).status == 400);
        assert(model(a, cloud ~ "ModelDocuments", `{"id":"d","value":"{}"}`).status == 201);
        assert(model(a, rest ~ "documents").text.canFind(`"d"`));
        assert(model(a, rest ~ "nodes", `{"id":"x","value":"[]"}`).status == 201);
        assert(model(a, cloud ~ "ModelNodes/$count").text == "1");
        assert(model(a, rest ~ "locations", `{"id":"l","value":"{}"}`).status == 400);
        assert(model(a, cloud ~ "ModelLocations/$count").text == "0");
        assert(model(a, cloud ~ "ModelSeries", entry).status == 400);
        assert(model(a, rest ~ "series").status == 200);
        reader.logout();

        a.users.saveRole("modelread", ["readModels"], "Read tenant models only");
        a.users.create("modelonly", "only-read-12345", "modelread");
        auto limited = new HdbClient(url);
        limited.login("a", "modelonly", "only-read-12345");
        assert(model(limited, rest ~ "keys").text.canFind("only-a"));
        assert(model(limited, cloud ~ "ModelKeys('k')").status == 200);
        assert(model(limited, rest ~ "keys", entry).status == 403);
        assert(model(limited, cloud ~ "ModelKeys", entry).status == 405);
        assert(change(limited, rest ~ "keys/k", HTTPMethod.PUT, entry).status == 403);
        assert(change(limited, rest ~ "keys/k", HTTPMethod.DELETE).status == 403);
        assert(change(limited, cloud ~ "ModelKeys('k')", HTTPMethod.DELETE).status == 405);
        limited.logout();

        enum place = `{"id":"berlin","value":"{\"name\":\"Berlin\",\"latitude\":52.52,\"longitude\":13.405}"}`;
        assert(model(a, rest ~ "locations", place).status == 201);
        assert(model(a, cloud ~ "ModelLocations('berlin')").text.canFind("Berlin"));
        assert(model(a, cloud ~ "ModelNodes", `{"id":"y","value":"[\"missing\"]"}`).status == 400);
        assert(model(a, cloud ~ "ModelNodes/$count").text == "1");

        enum series = `{"id":"1:m","value":"{\"name\":\"m\",\"tags\":{},\"samples\":[[123,5]]}"}`;
        enum updated = `{"value":"{\"name\":\"m\",\"tags\":{},\"samples\":[[123,5],[124,6]]}"}`;
        assert(model(a, rest ~ "series", series).status == 201);
        assert(model(a, rest ~ "series", series).status == 409);
        foreach (i; 0 .. 2)
            assert(change(a, cloud ~ "ModelSeries('1:m')", HTTPMethod.PUT, updated).status == 200);
        import std.array : split;
        auto saved = model(a, rest ~ "series/1:m");
        assert(saved.status == 200 && saved.text.canFind("124") && saved.text.split("124").length == 2);
        assert(change(a, rest ~ "series/1:m", HTTPMethod.PUT, entry).status == 400);
        assert(model(a, rest ~ "series/1:m").text == saved.text);
        assert(change(b, rest ~ "keys/k", HTTPMethod.DELETE).status == 404);
        assert(change(a, rest ~ "keys/k", HTTPMethod.PUT, `{"value":"next"}`).status == 200);
        assert(model(a, cloud ~ "ModelKeys('k')").text.canFind("next"));
        assert(change(a, cloud ~ "ModelKeys('k')/bad", HTTPMethod.DELETE).status == 400);
        assert(change(a, cloud ~ "ModelKeys('k')", HTTPMethod.DELETE).status == 204);
        assert(model(a, rest ~ "keys/k").status == 404);
        assert(change(a, rest ~ "documents/d", HTTPMethod.PUT, `{"value":"{}"}`).status == 200);
        assert(change(a, rest ~ "locations/berlin", HTTPMethod.PUT, place).status == 200);
        assert(model(a, rest ~ "nodes", `{"id":"y","value":"[\"x\"]"}`).status == 201);
        assert(change(a, rest ~ "nodes/x", HTTPMethod.DELETE).status == 409);
        assert(change(a, rest ~ "nodes/y", HTTPMethod.PUT, `{"value":"[]"}`).status == 200);
        foreach (suffix; ["nodes/x","nodes/y","documents/d","locations/berlin","series/1:m"])
            assert(change(a, rest ~ suffix, HTTPMethod.DELETE).status == 204);

        a.sql.execute("CREATE TABLE t (id INTEGER, name VARCHAR)");
        a.sql.execute("INSERT INTO t VALUES (1, 'Zoë')");
        assert(a.tables.list() == ["t"] && b.tables.list() == []);
        assert(statusOf({ b.sql.execute("SELECT * FROM t"); }) >= 400);

        // The SQL shell's view of a server
        auto remote = new HdbSqlClient(a);
        assert(remote.execute("SELECT name FROM t").rows[0][0].get!string == "Zoë" && remote.stats()[0].rows == 1);
        auto tx = remote.execute("BEGIN").transaction;
        // An open transaction of one tenant does not touch the other one
        b.sql.execute("CREATE TABLE only_b (x INTEGER)");
        remote.executeIn(tx, "ROLLBACK");

        // Export from one tenant, import into the other
        foreach (format; a.data.formats()) {
            auto file = a.data.exportTables(format, "t");
            assert(b.data.importTables(format, file.content, "t", "append", true).dryRun && b.tables.list() == ["only_b"]);
            assert(b.data.importTables(format, file.content, "t").tables[0].rows == 1);
            b.sql.execute("DROP TABLE t");
        }
        assert(statusOf({ a.data.exportTables("xml", "t"); }) == 400);
        assert(statusOf({ a.data.importTables("json", "{", "t"); }) == 400);
        assert(statusOf({ a.data.exportTables("json", "only_b"); }) == 404);

        // Backup, restore, and no way to the backups of the other tenant
        auto backup = a.backups.create("first").name;
        a.sql.execute("DELETE FROM t");
        assert(b.backups.list() == [] && statusOf({ b.backups.restore(backup); }) == 404);
        assert(statusOf({ b.backups.content(backup); }) == 404);
        a.backups.restore(backup);
        assert(a.sql.execute("SELECT COUNT(*) FROM t").rows[0][0].get!long == 1);
        assert(a.backups.upload(a.backups.content(backup).content).kind == "uploaded");
        assert(statusOf({ a.backups.upload("no backup"); }) == 400);

        // Errors in the language of the request
        a.language = "fr";
        auto e = collectException!RestException(a.tables.info("missing"));
        assert(e.status == 404 && e.msg.canFind("introuvable"), e.msg);
        a.language = "ja";
        assert(collectException!RestException(a.tables.info("missing")).msg.canFind("見つかりません"));
        a.language = "de";
        assert(collectException!RestException(a.tables.info("missing")).msg.canFind("nicht gefunden"));
        a.language = "es"; // unknown: English
        assert(collectException!RestException(a.tables.info("missing")).msg.canFind("not found"));

        // The web console
        auto login = send(url ~ "/admin/login", HTTPMethod.GET, "", ["Accept-Language": "ja"]);
        assert(login.status == 200 && login.text.canFind("サインイン") && login.csp.canFind("default-src 'self'"));
        assert(send(url ~ "/admin/users").status.among(302, 303));
        auto entered = send(url ~ "/admin/login", HTTPMethod.POST, "tenant=a&user=boss&password=correct-horse-a1234");
        assert(entered.cookie.length, entered.text);
        string[string] session = ["Cookie": "hdb_session=" ~ entered.cookie];
        auto page = send(url ~ "/admin/tables/t", HTTPMethod.GET, "", session);
        assert(page.status == 200 && page.text.canFind("Zoë") && page.text.canFind("left-sidebar") && page.text.canFind("right-sidebar"));
        assert(send(url ~ "/admin/tables/only_b", HTTPMethod.GET, "", session).status == 404);
        session["Origin"] = "https://evil.example";
        assert(send(url ~ "/admin/tables/t/drop", HTTPMethod.POST, "confirm=t", session).status == 403);
        assert(a.tables.list() == ["t"]);
        assert(send(url ~ "/assets/../dub.sdl").status.among(302, 303, 400, 401, 404));
        assert(send(url ~ "/assets/htmx.min.js").status == 200);

        // A disabled tenant: its sessions end
        system.tenants.update("b", false);
        assert(statusOf({ b.tables.list(); }) == 401);
        a.logout();
        assert(statusOf({ a.tables.list(); }) == 401);
        host.stop();
        assert(collectException(anonymous.health()) !is null);
    });
    if (failure !is null)
        throw failure;
}

/// HTTP and HTTPS at the same time, only one of them, and none next to a Unix socket.
unittest {
    import core.time : seconds;
    import std.file : exists, mkdirRecurse, rmdirRecurse, tempDir;
    import std.path : buildPath;
    import std.process : execute, thisProcessID;
    import vibe.http.client : HTTPClientSettings;
    import vibe.stream.tls : TLSPeerValidationMode;

    auto dir = buildPath(tempDir, "hdb-tls-" ~ thisProcessID.to!string);
    mkdirRecurse(dir);
    scope (exit)
        rmdirRecurse(dir);
    DatabaseConfig config;
    config.port = 0;
    config.storage = "memory";
    config.adminPassword = config.systemAdminPassword = password;
    config.tlsCertFile = buildPath(dir, "cert.pem");
    config.tlsKeyFile = buildPath(dir, "key.pem");
    execute(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost",
            "-keyout", config.tlsKeyFile, "-out", config.tlsCertFile]);
    assert(config.tlsCertFile.exists, "this test needs the program openssl");

    auto failure = runInEventLoop({
        auto trusting = new HTTPClientSettings;
        trusting.connectTimeout = trusting.readTimeout = 5.seconds;
        trusting.tlsContextSetup = (scope context) @safe nothrow {
            try
                context.peerValidationMode = TLSPeerValidationMode.none;
            catch (Exception) {
            }
        };
        Reply login(string url) @safe {
            Reply r;
            requestHTTP(url ~ "/admin/login", (scope HTTPClientRequest req) {
                req.method = HTTPMethod.POST;
                req.writeBody(cast(const(ubyte)[]) ("user=admin&password=" ~ password), "application/x-www-form-urlencoded");
            }, (scope HTTPClientResponse res) {
                r.status = res.statusCode;
                r.text = res.headers.get("Strict-Transport-Security", "");
                foreach (c; res.cookies.byKeyValue)
                    if (c.key.canFind("session"))
                        r.cookie = c.key ~ (c.value.secure ? " secure" : "");
                res.dropBody();
            }, trusting);
            return r;
        }

        void withHost(Switch http, Switch https, void delegate(DatabaseHost) @safe check) @safe {
            config.httpEnabled = http;
            config.httpsEnabled = https;
            auto host = new DatabaseHost(config);
            host.start();
            scope (exit)
                host.stop();
            check(host);
        }

        withHost(Switch.on, Switch.automatic, (host) {
            assert(host.port && host.httpsPort && host.port != host.httpsPort);
            // Cookies know no ports: each protocol has a name of its own, and HTTP stays usable
            auto plain = login("http://127.0.0.1:" ~ host.port.to!string);
            assert(plain.status.among(302, 303) && plain.cookie == "hdb_session" && plain.text == "", plain.cookie);
            auto secure = login("https://127.0.0.1:" ~ host.httpsPort.to!string);
            assert(secure.cookie == "hdb_session_https secure" && secure.text == "max-age=0", secure.cookie);
        });
        withHost(Switch.automatic, Switch.automatic, (host) {
            assert(host.port == host.httpsPort);
            assert(login("https://127.0.0.1:" ~ host.port.to!string).text == "max-age=31536000");
        });
        withHost(Switch.automatic, Switch.off, (host) {
            assert(host.httpsPort == 0 && login("http://127.0.0.1:" ~ host.port.to!string).status.among(302, 303));
        });
        config.unixSocket = buildPath(dir, "hdb.sock");
        withHost(Switch.off, Switch.off, (host) { assert(host.port == 0 && host.httpsPort == 0 && config.unixSocket.exists); });
        config.unixSocket = "";
        config.httpEnabled = config.httpsEnabled = Switch.off;
        assert(collectException(new DatabaseHost(config)).msg.canFind("HDB_HTTP_ENABLED"));
    });
    if (failure !is null)
        throw failure;
}

/// Desktop: no login and no REST; only who knows the key of the window gets in, as the local user.
unittest {
    DatabaseConfig config;
    config.port = 0;
    config.mode = "desktop";
    config.storage = "memory";
    auto failure = runInEventLoop({
        auto host = new DatabaseHost(config);
        host.localUserName = "ada";
        host.start();
        scope (exit)
            host.stop();
        auto url = "http://127.0.0.1:" ~ host.port.to!string;
        assert(send(url ~ "/admin").status == 401 && send(url ~ "/admin/enter/wrong").status == 403);
        assert(send(url ~ "/api/v1/tables").status.among(401, 404));
        auto entered = send(url ~ "/admin/enter/" ~ host.entryKey);
        assert(entered.status.among(302, 303) && entered.cookies.length, entered.status.to!string);
        auto page = send(url ~ "/admin", HTTPMethod.GET, "", ["Cookie": entered.cookies]);
        assert(page.status == 200 && page.text.canFind("ada") && !page.text.canFind("/admin/logout"));
        // the key opens the console only
        assert(send(url ~ "/api/v1/tables", HTTPMethod.GET, "", ["Cookie": entered.cookies]).status.among(401, 404));
    });
    if (failure !is null)
        throw failure;
}
