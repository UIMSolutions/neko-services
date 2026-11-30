/* global QUnit */
sap.ui.define([
  "neko/monitoring/model/formatter",
  "sap/ui/core/library"
], function (formatter, coreLibrary) {
  "use strict";

  var ValueState = coreLibrary.ValueState;

  QUnit.module("formatter");

  QUnit.test("timestamp accepts numbers and Int64 strings", function (assert) {
    var iMillis = Date.UTC(2026, 10, 25, 12, 0, 5);
    assert.strictEqual(formatter.timestamp(iMillis), formatter.timestamp(String(iMillis)));
    assert.ok(/2026-11-25 \d\d:00:05/.test(formatter.timestamp(iMillis)));
    assert.strictEqual(formatter.timestamp(0), "");
    assert.strictEqual(formatter.timestamp(undefined), "");
  });

  QUnit.test("relative", function (assert) {
    var iNow = 10000000;
    assert.strictEqual(formatter.relative(iNow - 12000, iNow), "12 s ago");
    assert.strictEqual(formatter.relative(iNow - 5 * 60000, iNow), "5 min ago");
    assert.strictEqual(formatter.relative(iNow - 3 * 3600000, iNow), "3 h ago");
    assert.strictEqual(formatter.relative(0, iNow), "");
  });

  QUnit.test("metricValue", function (assert) {
    assert.ok(/^93[.,]46 %$/.test(formatter.metricValue(93.456, "percent")));
    assert.strictEqual(formatter.metricValue(12, "milliseconds"), "12 ms");
    assert.strictEqual(formatter.metricValue(3, "none"), "3");
    assert.strictEqual(formatter.metricValue(null, "percent"), "");
  });

  QUnit.test("health state and icon", function (assert) {
    assert.strictEqual(formatter.healthState("ok"), ValueState.Success);
    assert.strictEqual(formatter.healthState("warning"), ValueState.Warning);
    assert.strictEqual(formatter.healthState("critical"), ValueState.Error);
    assert.strictEqual(formatter.healthState("unknown"), ValueState.None);
    assert.strictEqual(formatter.healthIcon("critical"), "sap-icon://status-negative");
    assert.strictEqual(formatter.healthIcon("unknown"), "sap-icon://question-mark");
  });

  QUnit.test("severity and alert state", function (assert) {
    assert.strictEqual(formatter.severityState("critical"), ValueState.Error);
    assert.strictEqual(formatter.severityState("fatal"), ValueState.Error);
    assert.strictEqual(formatter.severityState("warning"), ValueState.Warning);
    assert.strictEqual(formatter.alertState("open"), ValueState.Error);
    assert.strictEqual(formatter.alertState("acknowledged"), ValueState.Warning);
    assert.strictEqual(formatter.alertState("resolved"), ValueState.Success);
  });

  QUnit.test("duration and list", function (assert) {
    assert.strictEqual(formatter.duration(850), "850 ms");
    assert.strictEqual(formatter.duration("1250"), "1.25 s");
    assert.strictEqual(formatter.duration(null), "");
    assert.strictEqual(formatter.list(["a", "b"]), "a, b");
    assert.strictEqual(formatter.list(null), "");
  });
});
