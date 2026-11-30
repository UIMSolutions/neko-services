/* global QUnit */
sap.ui.define([
  "neko/monitoring/model/session"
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
        text: function () { return Promise.resolve(aResult[1] === null ? "" : JSON.stringify(aResult[1])); }
      });
    };
  }

  QUnit.module("session", {
    beforeEach: function () { window.sessionStorage.removeItem("neko.monitoring.session"); },
    afterEach: function () { window.sessionStorage.removeItem("neko.monitoring.session"); }
  });

  QUnit.test("decodeJwt / hasScope", function (assert) {
    var sToken = "x." + b64url({ sub: "u1", exp: 10, scope: ["monitoring.Read"] }) + ".y";
    assert.strictEqual(Session.decodeJwt(sToken).sub, "u1");
    assert.strictEqual(Session.decodeJwt("garbage"), null);
    assert.ok(Session.hasScope(["monitoring.Read"], "Read"));
    assert.notOk(Session.hasScope(["monitoring.Read"], "Write"));
    assert.ok(Session.hasScope(["neko-monitoring!t1.Admin"], "Write"), "Admin implies every scope");
  });

  QUnit.test("login stores tokens and exposes scopes", function (assert) {
    var aCalls = [];
    var sAccess = "h." + b64url({ exp: Math.floor(Date.now() / 1000) + 900 }) + ".s";
    var oSession = new Session({
      apiRoot: "api",
      fetch: fakeFetch({
        "POST api/auth/login": [200, { access_token: sAccess, refresh_token: "r1", expires_in: 900 }],
        "GET api/auth/me": [200, { userName: "jane", displayName: "Jane Doe", scopes: ["monitoring.Read", "monitoring.Write"], authMethod: "local" }]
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
      assert.ok(window.sessionStorage.getItem("neko.monitoring.session").indexOf("r1") > 0);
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
});
