/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// First-start initialisation: initial administrator and a default repository.
module neko.services.documents.application.services.bootstrap;

import neko.services.documents.domain;
import neko.services.documents.ports;

@safe:

struct BootstrapResult {
  bool adminCreated;
  string adminUserName;
  /// Only set when the password was generated (log it once, never store it).
  string generatedPassword;
  bool repositoryCreated;
}

class BootstrapService {
  private IUserRepository users;
  private IRepositoryRepository repositories;
  private IPasswordHasher hasher;
  private ISecretGenerator secrets;

  this(IUserRepository users, IRepositoryRepository repositories, IPasswordHasher hasher, ISecretGenerator secrets) {
    this.users = users;
    this.repositories = repositories;
    this.hasher = hasher;
    this.secrets = secrets;
  }

  /// Create an administrator if the tenant has no users yet, and the
  /// repository `defaultRepository` if the tenant has no repositories ("" = none).
  BootstrapResult run(TenantId tenant, string adminUserName, string adminPassword, string defaultRepository) {
    BootstrapResult result;
    auto now = nowMillis();

    User admin;
    if (users.count(tenant) == 0) {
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

    if (defaultRepository.length > 0 && repositories.count(tenant) == 0) {
      Repository r;
      r.id = RepositoryId(newId());
      r.tenantId = tenant;
      r.name = defaultRepository;
      r.description = "Default repository";
      r.createdAt = now;
      r.updatedAt = now;
      r.createdBy = admin.id;
      repositories.save(r);
      result.repositoryCreated = true;
    }
    return result;
  }
}
