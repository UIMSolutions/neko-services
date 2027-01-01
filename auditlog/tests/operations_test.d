/// Backup, restore, import and export.
module tests.operations_test;

import std.algorithm : canFind, map;
import std.array : array;
import std.exception : assertThrown, collectException;
import tests.support;
import neko.services.auditlog;

private void writeLog(Container c, string tenant, string message) {
  WriteAuditLogRequest w;
  w.tenantId = toId!TenantId(tenant);
  w.category = AuditCategory.dataModification;
  w.message = message;
  w.attributes = [AuditAttribute("name", "old", "new, \"quoted\"")];
  assert(c.ports.writeAuditLog.writeAuditLog(w).isSuccess);
}

private string[] messages(Container c, string tenant) {
  auto q = AuditLogQueryRequest(toId!TenantId(tenant), [AuditCategory.dataModification]);
  return c.ports.retrieveAuditLogs.queryAuditLogs(q).map!(e => e.message).array;
}

unittest { // backup and restore keep to one tenant
  auto c = testContainer(testConfig());
  auto root = c.loginAs("default", "admin", adminPassword);
  c.ports.manageTenants.createTenant(root, CreateTenantRequest("acme", "", "anna", "anna-password"));
  auto anna = c.loginAs("acme", "anna", "anna-password");
  c.writeLog("default", "of default");
  c.writeLog("acme", "first");

  auto backup = parseJsonString(c.ports.backup.createBackup(anna).toString);
  assert(!backup.toString.canFind("of default"));
  c.writeLog("acme", "second");
  auto report = c.ports.backup.restoreBackup(anna, backup, false);
  assert(report.sourceTenant == "acme");
  assert(c.messages("acme") == ["first"]);
  assert(c.messages("default") == ["of default"]);
  c.loginAs("acme", "anna", "anna-password"); // the restored login works

  // Another tenant's backup only on purpose, and then it changes owner
  assertThrown!AuditValidationException(c.ports.backup.restoreBackup(root, backup, false));
  c.ports.backup.restoreBackup(root, backup, true);
  assert(c.messages("default") == ["first"]);
  assert(c.messages("acme") == ["first"]);
}

unittest { // damaged and hostile backups change nothing
  auto c = testContainer(testConfig());
  auto root = c.loginAs("default", "admin", adminPassword);
  c.ports.manageTenants.createTenant(root, CreateTenantRequest("acme", "", "anna", "anna-password"));
  auto anna = c.loginAs("acme", "anna", "anna-password");
  c.writeLog("acme", "first");

  auto damaged = parseJsonString(c.ports.backup.createBackup(anna).toString);
  damaged["collections"]["audit_logs"][0]["message"] = "forged";
  assertThrown!AuditValidationException(c.ports.backup.restoreBackup(anna, damaged, false));
  assertThrown!AuditValidationException(c.ports.backup.restoreBackup(anna, parseJsonString(`{"a":1}`), false));
  // A valid file whose administrator has more rights than the one who restores it
  auto stronger = c.ports.backup.createBackup(root);
  assertThrown!AccessDeniedException(c.ports.backup.restoreBackup(anna, stronger, true));
  assert(c.messages("acme") == ["first"]);
}

unittest { // all formats survive a round trip into another tenant
  foreach (format; ["json", "yaml", "csv"]) {
    auto c = testContainer(testConfig());
    auto root = c.loginAs("default", "admin", adminPassword);
    c.ports.manageTenants.createTenant(root, CreateTenantRequest("acme", "", "anna", "anna-password"));
    auto anna = c.loginAs("acme", "anna", "anna-password");
    c.writeLog("default", "=1+1, \"日本\"\nsecond line");
    c.writeLog("default", "4711");

    auto file = c.ports.transfer.exportData(root, "audit_logs", format, 0, 0);
    auto check = c.ports.transfer.importData(anna, "audit_logs", format, file.content, true);
    assert(check.errors.length == 0, format ~ ": " ~ check.errors.join("; "));
    assert(check.imported == file.records && c.messages("acme").length == 0, format);
    auto done = c.ports.transfer.importData(anna, "audit_logs", format, file.content, false);
    assert(done.imported == file.records, format);
    assert(c.messages("acme") == c.messages("default"), format);
    assert(c.ports.transfer.importData(anna, "audit_logs", format, file.content, false).skipped == file.records, format);

    auto original = c.ports.retrieveAuditLogs.queryAuditLogs(AuditLogQueryRequest(toId!TenantId("default")));
    foreach (e; original) {
      auto copy = c.ports.retrieveAuditLogs.getAuditLog(toId!TenantId("acme"), e.id);
      assert(copy.timestamp == e.timestamp && copy.attributes == e.attributes && copy.category == e.category, format);
      assert(copy.tenantId.idText == "acme", format);
    }
  }
}

unittest { // one bad record stops the whole import
  auto c = testContainer(testConfig());
  auto root = c.loginAs("default", "admin", adminPassword);
  auto r = c.ports.transfer.importData(root, "audit_logs", "json", `[
    {"message":"good","category":"dataModification","timestamp":"2027-01-01T00:00:00Z"},
    {"message":"bad","category":"nonsense","timestamp":"2027-01-01T00:00:00Z"},
    {"message":"no time","category":"configuration"}, 5]`, false);
  assert(r.errors.length == 3 && r.imported == 0);
  assert(c.messages("default").length == 0);
  foreach (format; ["json", "yaml", "csv"])
    assertThrown!AuditValidationException(c.ports.transfer.importData(root, "audit_logs", format, "{\"a\": \"", false), format);
  assertThrown!AuditValidationException(c.ports.transfer.importData(root, "users", "json", "[]", false));
}

unittest { // health follows the storage and the shutdown
  static class Broken : MemoryDocumentStorage {
    bool down;
    override void ping() {
      if (down)
        throw new Exception("secret host name");
    }
  }

  auto storage = new Broken();
  auto c = testContainer(testConfig(), storage);
  assert(c.ports.health.check.isReady);
  storage.down = true;
  auto r = c.ports.health.check;
  assert(!r.isReady && r.status == "DOWN" && !r.components[0].detail.canFind("secret"));
  storage.down = false;
  c.ports.health.beginShutdown();
  assert(c.ports.health.check.status == "DRAINING");
}
