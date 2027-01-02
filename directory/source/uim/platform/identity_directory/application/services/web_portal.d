/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Application service behind the self-service web interface: maps the
/// directory use cases (users, groups, audit log) onto IWebPortalService.
module neko.services.directory.application.services.web_portal;

import std.algorithm : canFind, filter, map, sort;
import std.array : array;
import std.string : strip, toLower;
import std.typecons : Nullable, nullable;
import neko.services.directory;

mixin(ShowModule!());

@safe:

class WebPortalService : IWebPortalService {
  protected DirectoryPorts ports;

  this(DirectoryPorts ports) {
    this.ports = ports;
  }

  WebOutcome signIn(string tenant, string userName, string password, string ipAddress, out WebAccount account) {
    auto t = TenantId(tenant);
    auto user = ports.users.findByUserName(t, userName.strip);
    // Same answer for unknown users and wrong passwords: no user enumeration.
    if (user.isNull)
      return WebOutcome.failure(401, "");
    auto result = ports.users.authenticate(t, user.id, password, ipAddress, UserId(user.id.value));
    if (!result.isSuccess)
      return WebOutcome.failure(result.code ? result.code : 401, "");
    account = toAccount(ports.users.get(t, user.id));
    return WebOutcome.success(result.message);
  }

  WebAccount account(string tenant, string userId) {
    auto user = ports.users.get(TenantId(tenant), DirectoryUserId(userId));
    return user.isNull ? WebAccount.init : toAccount(user);
  }

  WebOutcome changePassword(string tenant, string userId, string currentPassword, string newPassword) {
    auto result = ports.users.changePassword(TenantId(tenant), DirectoryUserId(userId),
      currentPassword, newPassword, UserId(userId));
    return result.isSuccess ? WebOutcome.success(result.message)
      : WebOutcome.failure(result.code ? result.code : 422, result.message);
  }

  WebNotification[] notifications(string tenant, string userId, size_t limit) {
    auto user = ports.users.get(TenantId(tenant), DirectoryUserId(userId));
    if (user.isNull)
      return null;
    auto quotedId = "'" ~ userId ~ "'";
    auto quotedName = "'" ~ user.userName.toLower ~ "'";

    WebNotification[] items;
    foreach (e; ports.auditLog.list(TenantId(tenant))) { // newest first
      if (items.length >= limit)
        break;
      auto kind = kindOf(e, userId, quotedId, quotedName);
      if (kind.isNull)
        continue;
      items ~= WebNotification(e.id.value, kind.get, e.targetType == "Group" ? e.targetName : "",
        e.description, e.ipAddress, e.createdAt);
    }
    return items;
  }

  WebSearchHit[] search(string tenant, string query, size_t limit) {
    auto q = query.strip.toLower;
    if (q.length == 0)
      return null;
    auto t = TenantId(tenant);
    WebSearchHit[] hits;
    foreach (u; ports.users.list(t)) {
      if (hits.length >= limit)
        return hits;
      if ([u.userName, u.displayName, fullName(u), primaryEmail(u)].canFind!(s => s.toLower.canFind(q)))
        hits ~= WebSearchHit("user", u.id.value, fullName(u).length ? fullName(u) : u.userName,
          u.userName ~ (primaryEmail(u).length ? " · " ~ primaryEmail(u) : ""));
    }
    foreach (g; ports.groups.list(t)) {
      if (hits.length >= limit)
        break;
      if (g.displayName.toLower.canFind(q) || g.description.toLower.canFind(q))
        hits ~= WebSearchHit("group", g.id.value, g.displayName, g.description);
    }
    return hits;
  }

  // ── mapping ───────────────────────────────────────────────────────────

  protected static WebAccount toAccount(const DirectoryUser u) {
    WebAccount a;
    a.id = u.id.value;
    a.tenant = u.tenantId.value;
    a.userName = u.userName;
    a.displayName = u.displayName;
    a.givenName = u.givenName;
    a.familyName = u.familyName;
    a.title = u.title;
    a.email = primaryEmail(u);
    a.preferredLanguage = u.preferredLanguage;
    a.timezone = u.timezone;
    a.status = enumText(u.status);
    a.groups = u.groups.dup;
    a.inheritedGroups = u.inheritedGroups.dup;
    a.passwordPolicy = u.passwordPolicy;
    a.mustChangePassword = u.mustChangePassword;
    a.lastLoginAt = u.lastLoginAt;
    a.passwordChangedAt = u.passwordChangedAt;
    return a;
  }

  /// Which notification (if any) an audit event is for the given user.
  protected static Nullable!WebNotificationKind kindOf(const AuditEvent e, string userId,
    string quotedId, string quotedName) {
    alias K = WebNotificationKind;
    Nullable!K none;
    if (e.targetType == "Group") {
      // Membership events name the member in the description: "member '<id or name>' added"
      auto d = e.description.toLower;
      if (!(d.canFind(quotedId.toLower) || d.canFind(quotedName)))
        return none;
      if (e.eventType == AuditEventType.memberAdded)
        return nullable(K.groupJoined);
      if (e.eventType == AuditEventType.memberRemoved)
        return nullable(K.groupLeft);
      return none;
    }
    if (e.targetId != userId)
      return none;
    switch (e.eventType) {
    case AuditEventType.loginSuccess:
      return nullable(K.signIn);
    case AuditEventType.loginFailure:
      return nullable(K.signInFailed);
    case AuditEventType.passwordChanged:
      return nullable(K.passwordChanged);
    case AuditEventType.passwordReset:
      return nullable(K.passwordReset);
    case AuditEventType.passwordExpired:
      return nullable(K.passwordExpired);
    case AuditEventType.userLocked:
      return nullable(K.locked);
    case AuditEventType.userUnlocked:
      return nullable(K.unlocked);
    case AuditEventType.userUpdated:
      return nullable(K.profileUpdated);
    default:
      return none;
    }
  }
}
