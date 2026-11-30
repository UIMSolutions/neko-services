/* global QUnit */
sap.ui.define([
  "neko/documents/model/formatter"
], function (formatter) {
  "use strict";

  QUnit.module("formatter");

  QUnit.test("bytes", function (assert) {
    assert.strictEqual(formatter.bytes(0), "0 B");
    assert.strictEqual(formatter.bytes(1023), "1023 B");
    assert.strictEqual(formatter.bytes(1536), "1.5 KB");
    assert.strictEqual(formatter.bytes(104857600), "100 MB");
    assert.strictEqual(formatter.bytes(undefined), "0 B");
  });

  QUnit.test("status state and icons", function (assert) {
    assert.strictEqual(formatter.statusState("active"), "Success");
    assert.strictEqual(formatter.statusState("checkedOut"), "Warning");
    assert.strictEqual(formatter.statusState("revoked"), "None");
    assert.strictEqual(formatter.statusIcon("checkedOut"), "sap-icon://locked");
  });

  QUnit.test("document icon by kind / MIME type / category", function (assert) {
    assert.strictEqual(formatter.documentIcon("folder"), "sap-icon://folder-blank");
    assert.strictEqual(formatter.documentIcon("document", "application/pdf", "file"), "sap-icon://pdf-attachment");
    assert.strictEqual(formatter.documentIcon("document", "image/png", "file"), "sap-icon://attachment-photo");
    assert.strictEqual(formatter.documentIcon("document", "", "link"), "sap-icon://chain-link");
    assert.strictEqual(formatter.documentIcon("document", "application/x-unknown", "file"), "sap-icon://document");
  });

  QUnit.test("permission levels", function (assert) {
    assert.ok(formatter.canWrite("write") && formatter.canWrite("owner"));
    assert.notOk(formatter.canWrite("read"));
    assert.ok(formatter.canAdmin("admin"));
    assert.notOk(formatter.canAdmin("write"));
  });

  QUnit.test("lists and preview", function (assert) {
    assert.deepEqual(formatter.parseList(" pdf, docx ,, "), ["pdf", "docx"]);
    assert.strictEqual(formatter.list(["a", "b"]), "a, b");
    assert.ok(formatter.previewable("application/pdf"));
    assert.notOk(formatter.previewable("text/html"), "active content is never previewed");
  });
});
