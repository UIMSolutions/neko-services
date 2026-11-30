/* global QUnit */
sap.ui.define([
  "neko/logging/model/formatter",
  "sap/ui/core/library"
], function (formatter, coreLibrary) {
  "use strict";

  var ValueState = coreLibrary.ValueState;

  QUnit.module("formatter");

  QUnit.test("timestamp accepts numbers and Int64 strings", function (assert) {
    var iMillis = Date.UTC(2026, 10, 25, 12, 0, 0, 5);
    assert.strictEqual(formatter.timestamp(iMillis), formatter.timestamp(String(iMillis)));
    assert.ok(/2026-11-25 \d\d:00:00\.005/.test(formatter.timestamp(iMillis)));
    assert.strictEqual(formatter.timestamp(0), "");
    assert.strictEqual(formatter.timestamp(undefined), "");
  });

  QUnit.test("levelState", function (assert) {
    assert.strictEqual(formatter.levelState("fatal"), ValueState.Error);
    assert.strictEqual(formatter.levelState("error"), ValueState.Error);
    assert.strictEqual(formatter.levelState("warning"), ValueState.Warning);
    assert.strictEqual(formatter.levelState("info"), ValueState.Information);
    assert.strictEqual(formatter.levelState("debug"), ValueState.None);
  });

  QUnit.test("severity and alert state", function (assert) {
    assert.strictEqual(formatter.severityState("critical"), ValueState.Error);
    assert.strictEqual(formatter.alertState("open"), ValueState.Error);
    assert.strictEqual(formatter.alertState("acknowledged"), ValueState.Warning);
    assert.strictEqual(formatter.alertState("resolved"), ValueState.Success);
  });

  QUnit.test("duration", function (assert) {
    assert.strictEqual(formatter.duration(850), "850 ms");
    assert.strictEqual(formatter.duration("1250"), "1.25 s");
    assert.strictEqual(formatter.duration(125000), "2 min 5 s");
    assert.strictEqual(formatter.duration(null), "");
  });

  QUnit.test("list", function (assert) {
    assert.strictEqual(formatter.list(["a", "b"]), "a, b");
    assert.strictEqual(formatter.list(null), "");
  });
});
