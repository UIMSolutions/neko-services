/* global QUnit */
QUnit.config.autostart = false;
sap.ui.require([
  "neko/monitoring/test/unit/formatter.qunit",
  "neko/monitoring/test/unit/session.qunit"
], function () {
  "use strict";
  QUnit.start();
});
