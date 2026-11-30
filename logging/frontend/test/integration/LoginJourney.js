/* global QUnit */
/**
 * Runs against a live backend at the same origin, e.g.
 *   LOG_ADMIN_PASSWORD=admin-pass-1 ./build/neko-logging-service
 *   open http://localhost:8094/test/integration/opaTests.qunit.html
 */
sap.ui.define([
  "sap/ui/test/opaQunit",
  "sap/ui/test/Opa5",
  "sap/ui/test/actions/EnterText",
  "sap/ui/test/actions/Press"
], function (opaTest, Opa5, EnterText, Press) {
  "use strict";

  var sUser = new URLSearchParams(window.location.search).get("user") || "admin";
  var sPassword = new URLSearchParams(window.location.search).get("password") || "admin-pass-1";

  Opa5.extendConfig({ viewNamespace: "neko.services.logging.view.", autoWait: true, timeout: 30 });
  window.sessionStorage.removeItem("neko.services.logging.session");

  QUnit.module("Login");

  opaTest("shows the login page when not signed in", function (Given, When, Then) {
    Given.iStartMyUIComponent({ componentConfig: { name: "neko.services.logging", async: true }, hash: "logs" });
    Then.waitFor({ id: "loginButton", viewName: "Login", success: function () { Opa5.assert.ok(true, "login page"); } });
  });

  opaTest("rejects a wrong password", function (Given, When, Then) {
    When.waitFor({ id: "userInput", viewName: "Login", actions: new EnterText({ text: sUser }) });
    When.waitFor({ id: "passwordInput", viewName: "Login", actions: new EnterText({ text: "definitely-wrong-1" }) });
    When.waitFor({ id: "loginButton", viewName: "Login", actions: new Press() });
    Then.waitFor({
      id: "loginError", viewName: "Login",
      matchers: function (oStrip) { return oStrip.getVisible(); },
      success: function () { Opa5.assert.ok(true, "error shown"); }
    });
  });

  opaTest("signs in and returns to the requested tab", function (Given, When, Then) {
    When.waitFor({ id: "passwordInput", viewName: "Login", actions: new EnterText({ text: sPassword }) });
    When.waitFor({ id: "loginButton", viewName: "Login", actions: new Press() });
    Then.waitFor({
      id: "tabs", viewName: "Main",
      matchers: function (oTabs) { return oTabs.getSelectedKey() === "logs"; },
      success: function () { Opa5.assert.ok(true, "logs tab"); }
    });
    Then.iTeardownMyUIComponent();
  });
});
