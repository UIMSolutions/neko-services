/* global QUnit */
QUnit.config.autostart = false;
sap.ui.require([
  "neko/documents/test/unit/formatter.qunit",
  "neko/documents/test/unit/session.qunit"
], function () {
  "use strict";
  QUnit.start();
});
