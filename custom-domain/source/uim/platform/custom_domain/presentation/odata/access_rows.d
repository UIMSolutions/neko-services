/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Entity → row of the administration, the notifications and the search.
/// Password hashes are never part of a row.
module uim.platform.custom_domain.presentation.odata.access_rows;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

private void list(ref Json j, string name, const string[] values) {
  j[name] = texts(values);
  j[name ~ "Text"] = values.join(", ");
}

private Json textOrNull(string value) {
  return value.length > 0 ? Json(value) : Json(null);
}

Json tenantRow(const TenantEntry e, size_t domains, size_t users) {
  auto j = auditRow(e);
  auto q = e.quota;
  j["name"] = e.name;
  j["description"] = e.description;
  j["plan"] = cast(string) e.plan;
  j["status"] = cast(string) e.status;
  j["adminUser"] = e.adminUser;
  j["adminPassword"] = Json(null); // write-only
  j["contactEmail"] = e.contactEmail;
  j["maxDomains"] = e.maxDomains;
  j["maxCertificates"] = e.maxCertificates;
  j["maxUsers"] = e.maxUsers;
  j["domainQuota"] = q.domains;
  j["certificateQuota"] = q.certificates;
  j["userQuota"] = q.users;
  j["domainCount"] = domains;
  j["userCount"] = users;
  return j;
}

Json userRow(const UserAccount u, const string[] scopes, long now) {
  auto j = auditRow(u);
  j["displayName"] = u.displayName;
  j["email"] = u.email;
  j["language"] = u.language;
  j["password"] = Json(null); // write-only
  list(j, "roles", u.roles);
  list(j, "scopes", scopes);
  j["locked"] = u.locked;
  j["temporarilyLocked"] = !u.locked && u.isLockedAt(now);
  j["failedLogins"] = u.failedLogins;
  j["lastLoginAt"] = isoTime(u.lastLoginAt);
  return j;
}

Json settingsRow(const TenantSettings s, TenantId t) {
  return Json(["tenantId": Json(t.value), "defaultLanguage": Json(s.defaultLanguage), "expiryWarningDays": Json(s.expiryWarningDays),
    "logRetentionDays": Json(s.logRetentionDays), "updatedAt": isoTime(s.updatedAt), "updatedBy": Json(s.updatedBy.value)]);
}

Json roleRow(const Role r, size_t users) {
  auto j = auditRow(r);
  j["name"] = r.name;
  j["description"] = r.description;
  list(j, "scopes", r.scopes);
  j["builtIn"] = r.builtIn;
  j["userCount"] = users;
  return j;
}

Json logEntryRow(const LogEntry e) {
  auto j = auditRow(e);
  j["category"] = cast(string) e.category;
  j["severity"] = cast(string) e.severity;
  j["eventType"] = e.eventType;
  j["subject"] = e.subject;
  j["actor"] = e.createdBy.value;
  j["message"] = e.message;
  j["details"] = e.details;
  return j;
}

Json notificationRow(const Notification n) {
  auto j = Json.emptyObject;
  j["id"] = n.id;
  j["kind"] = n.kind;
  j["priority"] = cast(string) n.priority;
  j["title"] = n.title;
  j["description"] = n.description;
  j["createdAt"] = isoTime(n.createdAt);
  j["targetType"] = textOrNull(n.targetType);
  j["targetId"] = textOrNull(n.targetId);
  return j;
}

Json searchHitRow(const SearchHit h) {
  auto j = Json.emptyObject;
  j["type"] = h.type;
  j["id"] = h.id;
  j["title"] = h.title;
  j["description"] = h.description;
  j["score"] = h.score;
  return j;
}

///
unittest {
  UserAccount u;
  u.passwordHash = "pbkdf2-sha256$1$x$y";
  u.roles = ["Viewer"];
  auto row = userRow(u, ["Read"], 0);
  assert(!row.toString.canFind("pbkdf2") && row["rolesText"].get!string == "Viewer" && row["scopes"].length == 1);
}
