/// Helpers shared by the tests.
module tests.support;

import std.file : mkdirRecurse, rmdirRecurse, tempDir, exists;
import std.path : buildPath;
import std.uuid : randomUUID;
import neko.services.auditlog;

/// A directory that disappears with the test.
struct TestDirectory {
  string path;

  static TestDirectory create() {
    TestDirectory d;
    d.path = buildPath(tempDir, "auditlog-test-" ~ randomUUID().toString);
    mkdirRecurse(d.path);
    return d;
  }

  @disable this(this);

  ~this() {
    if (path.length && path.exists)
      rmdirRecurse(path);
  }
}

enum adminPassword = "correct-horse-1";

/// Configuration with one administrator and volatile storage.
AuditLogConfig testConfig() {
  AuditLogConfig c;
  c.port = 0;
  c.adminPassword = adminPassword;
  c.publicDir = "public";
  return c;
}

/// Cheap password hashing keeps the tests fast.
Container testContainer(AuditLogConfig config, IDocumentStorage storage = null) {
  auto c = new Container(config, storage, new ScryptPasswordHasher(1024));
  c.prepareLogins();
  return c;
}

Caller loginAs(Container c, string tenant, string user, string password) {
  return c.ports.authenticate.login(LoginRequest(tenant, user, password)).caller;
}
