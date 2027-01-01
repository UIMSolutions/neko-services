/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.domain.types.tenant_key;

import std.ascii : isAlphaNum;
import neko.service;
import neko.services.auditlog.domain;

@safe:

/// Holds the tenant registry. Starts with "_", so it can never be a real tenant.
enum string systemTenant = "_system";

/// A tenant key ends up in paths, tokens and keys, so its alphabet is narrow:
/// letters, digits, "-" and "_", starting with a letter or digit, at most 64 characters.
bool isValidTenantKey(string key) pure nothrow @nogc {
  if (key.length == 0 || key.length > 64 || !isAlphaNum(key[0]))
    return false;
  foreach (char c; key)
    if (!isAlphaNum(c) && c != '-' && c != '_')
      return false;
  return true;
}

/// Checked conversion for input from outside.
TenantId tenantFromInput(string key) {
  if (!isValidTenantKey(key))
    throw new AuditValidationException("Invalid tenant id");
  return toId!TenantId(key);
}
///
unittest {
  assert(isValidTenantKey("acme-1"));
  assert(isValidTenantKey("2f1c9d0e-5f0a-4c55-9e07-6f0a3a1f2b3c"));
  assert(!isValidTenantKey(""));
  assert(!isValidTenantKey("../other"));
  assert(!isValidTenantKey(systemTenant));
}
