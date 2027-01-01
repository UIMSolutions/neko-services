/// Logins, roles and tenant isolation, without HTTP.
module tests.access_test;

import std.algorithm : canFind;
import std.exception : assertThrown;
import tests.support;
import neko.services.auditlog;

private Container twoTenants() {
  auto c = testContainer(testConfig());
  auto root = c.loginAs("default", "admin", adminPassword);
  c.ports.manageTenants.createTenant(root, CreateTenantRequest("acme", "Acme", "anna", "anna-password"));
  return c;
}

unittest { // sessions
  auto c = twoTenants();
  auto auth = c.ports.authenticate;
  auto r = auth.login(LoginRequest("acme", "ANNA", "anna-password")); // names ignore case
  assert(auth.resolve(r.token).userName == "anna");
  assertThrown!AuthenticationRequiredException(auth.resolve("default" ~ r.token["acme".length .. $])); // other tenant
  assertThrown!AuthenticationRequiredException(auth.resolve(r.token ~ "x"));
  auth.logout(r.token);
  assertThrown!AuthenticationRequiredException(auth.resolve(r.token));
  assertThrown!AuthenticationRequiredException(auth.login(LoginRequest("default", "anna", "anna-password")));

  // A deactivated tenant is out at once
  auto live = auth.login(LoginRequest("acme", "anna", "anna-password"));
  auto root = c.loginAs("default", "admin", adminPassword);
  c.ports.manageTenants.setTenantActive(root, "acme", false);
  assertThrown!AuthenticationRequiredException(auth.resolve(live.token));
  assertThrown!AuthenticationRequiredException(auth.login(LoginRequest("acme", "anna", "anna-password")));
}

unittest { // after five failures even the right password has to wait
  auto c = twoTenants();
  foreach (_; 0 .. 5)
    assertThrown!AuthenticationRequiredException(c.ports.authenticate.login(LoginRequest("acme", "anna", "no")));
  assertThrown!TooManyAttemptsException(c.ports.authenticate.login(LoginRequest("acme", "anna", "anna-password")));
}

unittest { // one tenant cannot reach another one's data through any guarded port
  auto c = twoTenants();
  auto anna = c.loginAs("acme", "anna", "anna-password");
  auto mine = c.ports.forCaller(anna);
  auto other = toId!TenantId("default");
  assertThrown!AccessDeniedException(mine.retrieveAuditLogs.queryAuditLogs(AuditLogQueryRequest(other)));
  assertThrown!AccessDeniedException(mine.browseRecords.listSecurityEvents(other));
  assertThrown!AccessDeniedException(mine.statistics.statistics(other));
  assertThrown!AccessDeniedException(mine.manageRetention.listPolicies(other));
  assertThrown!AccessDeniedException(mine.enforceRetention.enforce(other));
  assertThrown!AccessDeniedException(mine.manageExports.listExports(other));
  assertThrown!AccessDeniedException(mine.manageAuditConfig.getAuditConfig(other));
  WriteAuditLogRequest w;
  w.tenantId = other;
  w.message = "x";
  assertThrown!AccessDeniedException(mine.writeAuditLog.writeAuditLog(w));
  assertThrown!AccessDeniedException(c.ports.manageTenants.listTenants(anna));
  assertThrown!AuthenticationRequiredException(
    c.ports.forCaller(Caller.init).retrieveAuditLogs.countAuditLogs(other));
  assert(c.ports.manageUsers.listUsers(anna).length == 1);
}

unittest { // roles limit, and nobody can raise themselves
  auto c = twoTenants();
  auto anna = c.loginAs("acme", "anna", "anna-password");
  auto users = c.ports.manageUsers;
  users.createRole(anna, RoleInfo("hr", "", ["users.manage"]));
  users.createUser(anna, SaveUserRequest("rita", "", "", "rita-password", ["hr"], "", true));
  users.createUser(anna, SaveUserRequest("otto", "", "", "otto-password", ["auditor"], "", true));
  assertThrown!AuditValidationException(users.createUser(anna, SaveUserRequest("weak", "", "", "short", null, "", true)));
  assertThrown!RecordConflictException(users.createUser(anna, SaveUserRequest("Rita", "", "", "rita-password", null, "", true)));
  assertThrown!AccessDeniedException(
    users.createUser(anna, SaveUserRequest("evil", "", "", "evil-password", ["platform-administrator"], "", true)));

  auto rita = c.loginAs("acme", "rita", "rita-password");
  assertThrown!AccessDeniedException(
    users.updateUser(rita, rita.userId.idText, SaveUserRequest("rita", "", "", "", ["administrator"], "", true)));
  assertThrown!AccessDeniedException(users.createRole(rita, RoleInfo("more", "", ["logs.read"])));
  assertThrown!AccessDeniedException( // nor take over somebody stronger by setting their password
    users.updateUser(rita, anna.userId.idText, SaveUserRequest("anna", "", "", "taken-over-1", ["hr"], "", true)));

  auto otto = c.ports.forCaller(c.loginAs("acme", "otto", "otto-password"));
  otto.retrieveAuditLogs.countAuditLogs(toId!TenantId("acme"));
  WriteAuditLogRequest w;
  w.tenantId = toId!TenantId("acme");
  w.message = "x";
  assertThrown!AccessDeniedException(otto.writeAuditLog.writeAuditLog(w));
}

unittest { // logins leave traces in the audit log
  auto c = twoTenants();
  assertThrown(c.loginAs("acme", "anna", "wrong"));
  c.loginAs("acme", "anna", "anna-password");
  auto events = c.ports.browseRecords.listSecurityEvents(toId!TenantId("acme"));
  assert(events.length == 2);
}
