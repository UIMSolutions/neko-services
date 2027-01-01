/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What a role can allow.
module neko.services.auditlog.domain.enumerations.permission;

import neko.service;
import neko.services.auditlog.domain;

@safe:

enum Permission : string {
  logsRead = "logs.read",
  logsWrite = "logs.write",
  settingsRead = "settings.read",
  settingsManage = "settings.manage",
  dataExport = "data.export",
  dataImport = "data.import",
  backupCreate = "backup.create",
  backupRestore = "backup.restore",
  usersManage = "users.manage",
  tenantsManage = "tenants.manage",
}

/// Unknown names are an error: a typo must not silently change a role.
Permission toPermission(string value) {
  static foreach (m; EnumMembers!Permission)
    if (value == cast(string) m)
      return m;
  throw new AuditValidationException("Unknown permission: " ~ value);
}

Permission[] allPermissions() {
  return [EnumMembers!Permission];
}
