/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Seeds the default roles and the first administrator on an empty portal.
module uim.platform.portal.application.services.bootstrap;

import uim.platform.portal.domain;
import uim.platform.portal.ports;

@safe:

enum administratorRoleId = RoleId("administrator");
enum editorRoleId = RoleId("editor");
enum viewerRoleId = RoleId("viewer");

struct BootstrapResult {
  bool rolesCreated;
  bool adminCreated;
}

/// Create the default roles if none exist, and an administrator if there is no user.
BootstrapResult bootstrapPortal(PortalRepositories repos, IPasswordHasher hasher, string adminUser, string adminPassword) {
  BootstrapResult result;
  auto now = nowStdTime;
  if (repos.roles.count == 0) {
    repos.roles.save(Role(administratorRoleId, "Administrator", "All rights", allRights.dup, true, now, now));
    repos.roles.save(Role(editorRoleId, "Editor", "Maintains sites and files", [
        Right.dashboardView, Right.sitesRead, Right.sitesWrite, Right.sitesPublish,
        Right.filesRead, Right.filesWrite, Right.filesDelete
      ], false, now, now));
    repos.roles.save(Role(viewerRoleId, "Viewer", "Read-only access", [
        Right.dashboardView, Right.sitesRead, Right.filesRead
      ], false, now, now));
    result.rolesCreated = true;
  }
  if (repos.users.count == 0) {
    User u;
    u.id = UserId(newId());
    u.username = adminUser;
    u.displayName = "Administrator";
    u.passwordHash = hasher.hash(adminPassword);
    u.roleIds = [administratorRoleId];
    u.createdAt = u.updatedAt = now;
    repos.users.save(u);
    result.adminCreated = true;
  }
  return result;
}
