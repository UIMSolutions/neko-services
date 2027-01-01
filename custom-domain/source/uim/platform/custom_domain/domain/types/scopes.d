/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Authorization scopes (XSUAA local scope names; the built-in login maps
/// roles to the same names) and the caller of a use case.
///
///   Read     read every resource, the statistics, notifications and the search
///   Write    domains, keys, certificates, TLS configurations, mappings and DNS
///            records; implies Read
///   Admin    users, roles, the audit log and — in the provider tenant — the
///            tenant registry;
///            implies Read
module uim.platform.custom_domain.domain.types.scopes;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

enum string readScope = "Read";
enum string writeScope = "Write";
enum string adminScope = "Admin";

// each use creates a new array
enum string[] knownScopes = [readScope, writeScope, adminScope];

/// The canonical name of a scope ("" if unknown; case insensitive).
string canonicalScope(string name) {
  import std.uni : icmp;

  auto t = name.strip;
  foreach (k; knownScopes)
    if (icmp(k, t) == 0)
      return k;
  return "";
}

/// Validated, de-duplicated scopes in canonical order. Every scope implies
/// Read.
string[] normalizeScopes(const string[] scopes) {
  bool[string] wanted;
  foreach (s; scopes) {
    if (s.strip.length == 0)
      continue;
    auto canonical = canonicalScope(s);
    if (canonical.length == 0)
      throw CustomDomainException.invalid("error.unknownScope", s.strip, knownScopes.join(", "));
    wanted[canonical] = true;
  }
  if (wanted.length)
    wanted[readScope] = true;
  string[] result;
  foreach (k; knownScopes)
    if (k in wanted)
      result ~= k;
  return result;
}

/// Who calls a use case. `trusted` callers (the worker, an HTTP server
/// without authentication) pass every scope check; otherwise the scopes
/// come from the verified token.
struct Caller {
  UserId user;
  string[] scopes;
  bool trusted;

  /// A trusted local caller (worker, tests).
  static Caller system(string user = "system") {
    Caller c;
    c.user = UserId(user);
    c.trusted = true;
    return c;
  }

  /// A caller with the given scopes (token of the built-in login or XSUAA).
  static Caller withScopes(string user, const string[] scopes) {
    Caller c;
    c.user = UserId(user);
    c.scopes = scopes.dup;
    return c;
  }

  /// Scopes are matched exactly or by their local part ("app!t1.Write" → Write).
  bool has(string scope_) const {
    if (trusted)
      return true;
    foreach (s; scopes) {
      if (s == scope_)
        return true;
      auto dot = s.lastIndexOf('.');
      if (dot >= 0 && s[dot + 1 .. $] == scope_)
        return true;
    }
    return false;
  }

  void require(string scope_) const {
    if (!has(scope_))
      throw CustomDomainException.forbidden("error.missingScope", scope_);
  }
}

///
unittest {
  assert(normalizeScopes(["write", " admin "]) == ["Read", "Write", "Admin"]);
  assert(normalizeScopes(["admin"]) == ["Read", "Admin"]);
  assert(normalizeScopes([]).length == 0 && normalizeScopes(knownScopes) == knownScopes);
  assert(failsWith(CustomDomainErrorKind.invalid, () { normalizeScopes(["root"]); }));
  auto c = Caller.withScopes("ada", ["xsapp!t1.Write", "Read"]);
  assert(c.has("Write") && !c.has("Admin"));
  assert(failsWith(CustomDomainErrorKind.forbidden, () { c.require(adminScope); }));
  assert(Caller.system.has(adminScope));
}
