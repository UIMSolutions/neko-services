/* global QUnit */
QUnit.config.autostart = false;
sap.ui.require([
  "neko/logging/test/unit/formatter.qunit",
  "neko/logging/test/unit/session.qunit"
], function () {
  "use strict";
  QUnit.start();
});
