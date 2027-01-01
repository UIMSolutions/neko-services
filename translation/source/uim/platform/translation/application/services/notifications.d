/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Computes the notifications of the header (INotifications):
///
///   jobFailed        a translation job failed (medium)
///   quota            80 % of a quota of the tenant's plan used (Admin; medium)
///   suspendedTenant  a registered tenant is suspended (Admin of the provider; low)
///   change           configuration and operation changes of others (24 h)
///   lockedUser       a locked account (Admin; high)
///   failedLogins     three or more failed logins in 24 h (Admin; medium)
///
/// Ids are stable for the same situation, so the client can keep the read
/// state; texts come in the caller's language; the most urgent come first.
module uim.platform.translation.application.services.notifications;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// Most change notifications (the newest).
enum size_t maxChangeNotifications = 20;

/// The name in the details of an entry, else its subject.
private string nameOf(const LogEntry e) {
  import std.json : JSONType, parseJSON;

  try {
    auto details = parseJSON(e.details);
    if (details.type == JSONType.object)
      if (auto name = "name" in details.objectNoRef)
        if (name.type == JSONType.string && name.str.length)
          return name.str;
  } catch (Exception) { // not JSON: old or cut entries
  }
  return e.subject;
}

class NotificationService : INotifications {
  protected TranslationRepositories repos;
  protected IClock clock;
  protected TranslationPolicy policy;

  this(TranslationRepositories repos, IClock clock, TranslationPolicy policy) {
    this.repos = repos;
    this.clock = clock;
    this.policy = policy;
  }

  Notification[] list(TenantId t, const Caller caller, string language) {
    caller.require(readScope);
    auto now = clock.now;
    Notification[] items;
    string text(string key, const string[] args...) {
      return renderMessage(language, key, args);
    }

    foreach (j; repos.jobs.findByStatus(t, JobStatus.failed))
      items ~= Notification("jobFailed:" ~ j.id.value ~ ":" ~ j.attempts.to!string, "jobFailed", NotificationPriority.medium,
        text("notification.jobFailed", j.name), translateText(j.statusMessage, language), j.updatedAt, "job", j.id.value);

    // ── recent changes of others ──────────────────────────────────────────
    size_t changes;
    foreach (e; repos.logs.findSince(t, plusDays(now, -1))) {
      if (changes >= maxChangeNotifications)
        break;
      if ((e.category != LogCategory.configuration && e.category != LogCategory.operation) || e.createdBy == caller.user)
        continue;
      auto dot = max(0, e.eventType.indexOf('.'));
      auto kind = e.eventType[0 .. dot];
      auto action = "change" ~ e.eventType[dot .. $];
      if (!hasMessage(action) || !hasMessage("term." ~ kind))
        continue; // not a reported change
      auto gone = e.eventType.endsWith(".deleted");
      items ~= Notification("change:" ~ e.id.value, "change", NotificationPriority.low,
        text("notification.change", "@term." ~ kind, nameOf(e), "@" ~ action), text("notification.changeText", e.createdBy.value),
        e.createdAt, gone ? "" : kind, gone ? "" : e.subject);
      changes++;
    }

    // ── administration ────────────────────────────────────────────────────
    if (caller.has(adminScope)) {
      auto provider = TenantId(policy.providerTenant);
      if (t != provider) {
        auto entry = repos.tenants.findById(provider, TenantEntryId(t.value));
        if (!entry.isNull) {
          auto q = entry.quota;
          void quota(string what, long limit, long used) {
            if (TenantQuota.nearlyExhausted(limit, used))
              items ~= Notification("quota:" ~ what ~ ":" ~ used.to!string ~ ":" ~ limit.to!string, "quota",
                NotificationPriority.medium, text("notification.quota", "@nav." ~ what),
                text("notification.quotaText", "@enum." ~ cast(string) entry.plan, used.to!string, limit.to!string),
                now, "tenant", t.value);
          }

          quota("projects", q.projects, repos.projects.countAll(t));
          quota("texts", q.texts, repos.texts.countAll(t));
          quota("users", q.users, repos.users.countAll(t));
        }
      } else
        foreach (entry; repos.tenants.findAll(provider))
          if (!entry.isActive)
            items ~= Notification("suspendedTenant:" ~ entry.id.value ~ ":" ~ entry.updatedAt.to!string,
              "suspendedTenant", NotificationPriority.low, text("notification.suspendedTenant", entry.id.value),
              text("notification.suspendedTenantText"), entry.updatedAt, "tenant", entry.id.value);
      foreach (u; repos.users.findAll(t))
        if (u.isLockedAt(now))
          items ~= Notification("lockedUser:" ~ u.id.value ~ ":" ~ (u.locked ? "admin" : u.lockedUntil.to!string),
            "lockedUser", NotificationPriority.high, text("notification.lockedUser", u.id.value),
            text("notification.lockedUserText"), u.updatedAt, "user", u.id.value);
      auto failures = repos.logs.findSince(t, plusDays(now, -1)).filter!(e => e.eventType == "login.failed").array;
      if (failures.length >= 3)
        items ~= Notification("failedLogins:" ~ isoDateText(now) ~ ":" ~ failures.length.to!string, "failedLogins",
          NotificationPriority.medium, text("notification.failedLogins", failures.length.to!string),
          text("notification.failedLoginsText"), failures[0].createdAt, "log", "");
    }
    // most urgent first, then the newest
    static int rank(NotificationPriority p) {
      return p == NotificationPriority.high ? 0 : p == NotificationPriority.medium ? 1 : 2;
    }

    items.sort!((a, b) => rank(a.priority) != rank(b.priority) ? rank(a.priority) < rank(b.priority)
        : a.createdAt != b.createdAt ? a.createdAt > b.createdAt : a.id < b.id);
    return items;
  }
}
