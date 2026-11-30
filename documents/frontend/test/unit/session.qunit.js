/* global QUnit */
sap.ui.define([
  "neko/documents/model/session"
], function (Session) {
  "use strict";

  function b64url(o) {
    return window.btoa(JSON.stringify(o)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  /** Minimal fetch stub: map of "METHOD path" → [status, body]. */
  function fakeFetch(mRoutes, aCalls) {
    return function (sUrl, oInit) {
      aCalls.push({ url: sUrl, init: oInit });
      var vRoute = mRoutes[oInit.method + " " + sUrl];
      var aResult = typeof vRoute === "function" ? vRoute(oInit) : (vRoute || [404, { error: { message: "not found" } }]);
      return Promise.resolve({
        ok: aResult[0] < 300, status: aResult[0], statusText: "",
        headers: { get: function (sName) { return (aResult[2] || {})[sName] || null; } },
        text: function () { return Promise.resolve(aResult[1] === null ? "" : JSON.stringify(aResult[1])); },
        blob: function () { return Promise.resolve(new Blob([String(aResult[1])])); }
      });
    };
  }

  QUnit.module("session", {
    beforeEach: function () { window.sessionStorage.removeItem("neko.services.documents.session"); },
    afterEach: function () { window.sessionStorage.removeItem("neko.services.documents.session"); }
  });

  QUnit.test("decodeJwt / hasScope", function (assert) {
    var sToken = "x." + b64url({ sub: "u1", exp: 10, scope: ["documents.Read"] }) + ".y";
    assert.strictEqual(Session.decodeJwt(sToken).sub, "u1");
    assert.strictEqual(Session.decodeJwt("garbage"), null);
    assert.ok(Session.hasScope(["documents.Read"], "Read"));
    assert.notOk(Session.hasScope(["documents.Read"], "Write"));
    assert.ok(Session.hasScope(["neko-documents!t1.Admin"], "Write"), "Admin implies every scope");
  });

  QUnit.test("login stores tokens and exposes scopes", function (assert) {
    var aCalls = [];
    var sAccess = "h." + b64url({ exp: Math.floor(Date.now() / 1000) + 900 }) + ".s";
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "POST api/auth/login": [200, { access_token: sAccess, refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", displayName: "Jane Doe", scopes: ["documents.Read", "documents.Write"], authMethod: "local" }]
      }, aCalls)
    });
    return oSession.login("jane", "pw").then(function () {
      var oModel = oSession.getModel();
      assert.ok(oSession.isAuthenticated());
      assert.strictEqual(oModel.getProperty("/initials"), "JD");
      assert.ok(oModel.getProperty("/canWrite"));
      assert.notOk(oModel.getProperty("/canAdmin"));
      var oMe = aCalls.filter(function (c) { return c.url === "api/auth/me"; })[0];
      assert.strictEqual(oMe.init.headers.Authorization, "Bearer " + sAccess);
      assert.ok(window.sessionStorage.getItem("neko.services.documents.session").indexOf("r1") > 0);
      oSession.destroy();
    });
  });

  QUnit.test("modifying requests send the approuter CSRF token", function (assert) {
    var aCalls = [];
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "GET api/health": [200, { status: "UP" }, { "X-CSRF-Token": "tok-1" }],
        "POST api/auth/login": [200, { access_token: "a1", refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", scopes: [] }]
      }, aCalls)
    });
    return oSession.login("jane", "pw").then(function () {
      var oLogin = aCalls.filter(function (c) { return c.url === "api/auth/login"; })[0];
      assert.strictEqual(oLogin.init.headers["X-CSRF-Token"], "tok-1");
      oSession.destroy();
    });
  });

  QUnit.test("fetchJson refreshes once on 401", function (assert) {
    var aCalls = [];
    var iOverview = 0;
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "POST api/auth/login": [200, { access_token: "a1", refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", scopes: [] }],
        "POST api/auth/refresh": [200, { access_token: "a2", refresh_token: "r2", expires_in: 900 }],
        "GET api/overview": function (oInit) {
          iOverview++;
          return oInit.headers.Authorization === "Bearer a2" ? [200, { ok: true }] : [401, { error: { message: "expired" } }];
        }
      }, aCalls)
    });
    return oSession.login("jane", "pw").then(function () {
      return oSession.fetchJson("/overview");
    }).then(function (oData) {
      assert.ok(oData.ok);
      assert.strictEqual(iOverview, 2, "retried after refresh");
      assert.strictEqual(oSession.getAccessToken(), "a2");
      oSession.destroy();
    });
  });

  QUnit.test("failed refresh ends the session", function (assert) {
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "POST api/auth/login": [200, { access_token: "a1", refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", scopes: [] }],
        "POST api/auth/refresh": [401, { error: { message: "revoked" } }],
        "GET api/overview": [401, { error: { message: "expired" } }]
      }, [])
    });
    var bExpired = false;
    oSession.onExpired(function () { bExpired = true; });
    return oSession.login("jane", "pw").then(function () {
      return oSession.fetchJson("/overview");
    }).then(function () {
      assert.ok(false, "must fail");
    }, function (oError) {
      assert.strictEqual(oError.status, 401);
      assert.notOk(oSession.isAuthenticated());
      assert.ok(bExpired, "expired handler called");
      oSession.destroy();
    });
  });
  QUnit.test("fileNameOf parses Content-Disposition", function (assert) {
    assert.strictEqual(Session.fileNameOf("attachment; filename=\"a_b.pdf\"; filename*=UTF-8''a%C3%BCb.pdf"), "aüb.pdf");
    assert.strictEqual(Session.fileNameOf("attachment; filename=\"plain.txt\""), "plain.txt");
    assert.strictEqual(Session.fileNameOf(null), "");
  });

  QUnit.test("upload sends the file as raw body, blob downloads keep the token", function (assert) {
    var aCalls = [];
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "POST api/auth/login": [200, { access_token: "a1", refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", scopes: ["documents.Write"] }],
        "POST api/documents/upload?fileName=x.txt": [201, { id: "d1", versionLabel: "1.0" }],
        "GET api/documents/d1/content": [200, "hello", { "Content-Disposition": "attachment; filename=\"x.txt\"", "X-Version-Label": "1.0" }]
      }, aCalls)
    });
    var oFile = new Blob(["hello"], { type: "text/plain" });
    return oSession.login("jane", "pw").then(function () {
      return oSession.upload("/documents/upload?fileName=x.txt", oFile);
    }).then(function (oDoc) {
      assert.strictEqual(oDoc.versionLabel, "1.0");
      var oUpload = aCalls.filter(function (c) { return c.url === "api/documents/upload?fileName=x.txt"; })[0];
      assert.strictEqual(oUpload.init.body, oFile, "Blob is sent unchanged");
      assert.strictEqual(oUpload.init.headers["Content-Type"], "text/plain");
      assert.strictEqual(oUpload.init.headers.Authorization, "Bearer a1");
      assert.ok(oSession.getModel().getProperty("/canWrite"));
      assert.notOk(oSession.getModel().getProperty("/canAdmin"));
      return oSession.fetchJson("/documents/d1/content", { blob: true });
    }).then(function (oResult) {
      assert.strictEqual(oResult.fileName, "x.txt");
      assert.strictEqual(oResult.versionLabel, "1.0");
      assert.ok(oResult.blob instanceof Blob);
      oSession.destroy();
    });
  });
});
