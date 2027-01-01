/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A role that exists in every tenant and cannot be changed.
module neko.services.auditlog.domain.services.access_policy;

import neko.service;
import neko.services.auditlog.domain;

@safe:

struct BuiltinRole {
  string name;
  string description;
  Permission[] permissions;
}

/// Role rules.
struct AccessPolicy {
  enum string administrator = "administrator";
  enum string platformAdministrator = "platform-administrator";
  enum string auditor = "auditor";
  enum string writer = "writer";

  static BuiltinRole[] builtinRoles() {
    return [
      BuiltinRole(platformAdministrator, "Everything, including tenants", allPermissions),
      BuiltinRole(administrator, "Everything inside the tenant",
        allPermissions.filter!(p => p != Permission.tenantsManage).array),
      BuiltinRole(auditor, "Reads and exports audit data",
        [Permission.logsRead, Permission.settingsRead, Permission.dataExport]),
      BuiltinRole(writer, "Writes audit records, for services", [Permission.logsWrite]),
    ];
  }

  static bool isBuiltin(string role) {
    return builtinRoles.any!(r => r.name == role);
  }

  /// Union of the permissions of the named roles. Unknown roles give nothing.
  static Permission[] permissionsOf(const string[] roleNames, AuditRole[] customRoles) {
    bool[Permission] found;
    foreach (name; roleNames) {
      foreach (r; builtinRoles)
        if (r.name == name)
          foreach (p; r.permissions)
            found[p] = true;
      foreach (r; customRoles)
        if (r.name == name)
          foreach (p; r.permissions)
            found[toPermission(p)] = true;
    }
    return allPermissions.filter!(p => (p in found) !is null).array;
  }

  /// Nobody can hand out more than they have.
  static void ensureMayGrant(const Caller actor, const Permission[] granted) {
    foreach (p; granted)
      if (!actor.may(p))
        throw new AccessDeniedException("Cannot grant a permission you do not have: " ~ cast(string) p);
  }

  static void ensurePasswordStrength(string password) {
    if (password.length < 10)
      throw new AuditValidationException("The password needs at least 10 characters");
    if (password.length > 256)
      throw new AuditValidationException("The password is too long");
  }
}
///
unittest {
  import std.exception : assertThrown;

  auto custom = AuditRole(toId!TenantId("t"));
  custom.name = "backup";
  custom.permissions = ["backup.create"];
  assert(AccessPolicy.permissionsOf(["writer", "backup", "nope"], [custom])
      == [Permission.logsWrite, Permission.backupCreate]);

  Caller admin;
  admin.permissions = AccessPolicy.permissionsOf([AccessPolicy.administrator], null);
  assert(!admin.may(Permission.tenantsManage));
  assertThrown!AccessDeniedException(AccessPolicy.ensureMayGrant(admin, allPermissions));
}
