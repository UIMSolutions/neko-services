/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A login of one tenant.
module neko.services.auditlog.domain.entities.access;

import neko.service;
import neko.services.auditlog.domain;

@safe:

struct AuditUser {
  mixin TenantEntity!(AuditUserId);

  string userName;
  string displayName;
  string email;
  string passwordHash;
  string[] roles; /// names of built-in or custom roles
  string language;
  bool active = true;
}

/// A custom role of one tenant.
struct AuditRole {
  mixin TenantEntity!(AuditRoleId);

  string name;
  string description;
  string[] permissions;
}

/// A login session. The id is the SHA-256 of the token, so a stolen database holds no usable tokens.
struct AuditSession {
  mixin TenantEntity!(AuditSessionId);

  string userRef; /// AuditUser.id
  long expiresAt; /// stdTime
}

/// An entry of the tenant registry, stored under `systemTenant`. The id is the tenant key.
struct AuditTenant {
  mixin TenantEntity!(AuditTenantId);

  string name;
  bool active = true;
}
