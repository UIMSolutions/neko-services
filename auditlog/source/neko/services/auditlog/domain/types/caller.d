/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Who is acting, in which tenant, and what they may do.
module neko.services.auditlog.domain.types.caller;

import neko.service;
import neko.services.auditlog.domain;

@safe:

struct Caller {
  TenantId tenantId;
  UserId userId;
  string userName;
  string displayName;
  string language;
  string authMethod; /// "session", "jwt", "headers", "local"
  Permission[] permissions;

  bool isAuthenticated() const {
    return !tenantId.isEmpty && !userId.isEmpty;
  }

  bool may(Permission permission) const {
    foreach (p; permissions)
      if (p == permission)
        return true;
    return false;
  }

  /// Throws if the caller is unknown or lacks the permission.
  void require(Permission permission) const {
    if (!isAuthenticated)
      throw new AuthenticationRequiredException();
    if (!may(permission))
      throw new AccessDeniedException("Missing permission: " ~ cast(string) permission);
  }

  /// Like require, and the data must belong to the caller's own tenant.
  void require(Permission permission, TenantId tenant) const {
    require(permission);
    if (tenant != tenantId)
      throw new AccessDeniedException("Access to another tenant is not allowed");
  }
}
///
unittest {
  import std.exception : assertThrown;

  auto caller = Caller(toId!TenantId("a"), toId!UserId("u"));
  caller.permissions = [Permission.logsRead];
  caller.require(Permission.logsRead, toId!TenantId("a"));
  assertThrown!AccessDeniedException(caller.require(Permission.logsRead, toId!TenantId("b")));
  assertThrown!AccessDeniedException(caller.require(Permission.logsWrite));
  assertThrown!AuthenticationRequiredException(Caller.init.require(Permission.logsRead));
}
