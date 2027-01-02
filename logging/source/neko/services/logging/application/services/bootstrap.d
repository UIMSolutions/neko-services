/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// First-start initialisation: initial administrator and default configuration.
module neko.services.logging.application.services.bootstrap;

import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

struct BootstrapResult {
  bool adminCreated;
  string adminUserName;
  /// Only set when the password was generated (log it once, never store it).
  string generatedPassword;
}

class BootstrapService {
  private IUserRepository users;
  private ILogStreamRepository streams;
  private IRetentionPolicyRepository policies;
  private IPasswordHasher hasher;
  private ISecretGenerator secrets;

  this(IUserRepository users, ILogStreamRepository streams, IRetentionPolicyRepository policies,
      IPasswordHasher hasher, ISecretGenerator secrets) {
    this.users = users;
    this.streams = streams;
    this.policies = policies;
    this.hasher = hasher;
    this.secrets = secrets;
  }

  /// Create an administrator if the tenant has no users yet, plus a default
  /// stream and retention policy if none exist.
  BootstrapResult run(TenantId tenant, string adminUserName, string adminPassword, int defaultRetentionDays) {
    BootstrapResult result;
    auto now = nowMillis();

    if (users.count(tenant) == 0) {
      User admin;
      admin.id = UserId(newId());
      admin.tenantId = tenant;
      admin.userName = adminUserName;
      admin.displayName = "Administrator";
      admin.roles = [UserRole.admin];
      admin.createdAt = now;
      admin.updatedAt = now;
      if (adminPassword.length == 0) {
        adminPassword = secrets.randomToken(12) ~ "1a";
        result.generatedPassword = adminPassword;
      }
      admin.passwordHash = hasher.hash(adminPassword);
      users.save(admin);
      result.adminCreated = true;
      result.adminUserName = adminUserName;
    }

    if (policies.count(tenant) == 0) {
      RetentionPolicy p;
      p.id = RetentionPolicyId(newId());
      p.tenantId = tenant;
      p.name = "Default";
      p.description = "Default retention for logs and traces";
      p.retentionDays = defaultRetentionDays;
      p.isDefault = true;
      p.createdAt = now;
      p.updatedAt = now;
      policies.save(p);
    }

    if (streams.count(tenant) == 0) {
      LogStream s;
      s.id = LogStreamId(newId());
      s.tenantId = tenant;
      s.name = "application";
      s.description = "Default application log stream";
      s.createdAt = now;
      s.updatedAt = now;
      streams.save(s);
    }
    return result;
  }
}
