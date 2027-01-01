/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Computes the notifications of the header (INotifications):
///
///   certificateExpired   an active certificate has expired (high)
///   certificateExpiring  it expires within the warning period (high: 7 days; else medium)
///   trustedExpiring      a trusted client CA has expired or will soon (medium)
///   withoutCertificate   an active domain has no certificate (medium)
///   dnsFailed            the validation of a DNS record failed (medium)
///   weakTls              a TLS configuration allows TLS 1.0 or 1.1 (low)
///   quota            80 % of a quota of the tenant's plan used (Admin; medium)
///   suspendedTenant  a registered tenant is suspended (Admin of the provider; low)
///   change           configuration and operation changes of others (24 h)
///   lockedUser       a locked account (Admin; high)
///   failedLogins     three or more failed logins in 24 h (Admin; medium)
///
/// Ids are stable for the same situation, so the client can keep the read
/// state; texts come in the caller's language; the most urgent come first.
module uim.platform.custom_domain.application.services.notifications;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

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
  protected CustomDomainRepositories repos;
  protected IClock clock;
  protected CustomDomainPolicy policy;

  this(CustomDomainRepositories repos, IClock clock, CustomDomainPolicy policy) {
    this.repos = repos;
    this.clock = clock;
    this.policy = policy;
  }

  Notification[] list(TenantId t, const Caller caller, string language) {
    caller.require(readScope);
    auto now = clock.now;
    auto warningDays = repos.settingsOf(t).applyTo(policy).expiryWarningDays;
    Notification[] items;
    string text(string key, const string[] args...) {
      return renderMessage(language, key, args);
    }

    // ── certificates, domains, DNS, TLS ───────────────────────────────────
    void expiry(string kind, string target, string id, string name, long validTo, long updatedAt) {
      if (validTo <= 0 || validTo > plusDays(now, warningDays))
        return;
      auto days = (validTo - now) / hnsecsPerDayL;
      auto gone = validTo <= now;
      items ~= Notification(kind ~ (gone ? "Expired:" : "Expiring:") ~ id ~ ":" ~ validTo.to!string,
        kind ~ (gone ? "Expired" : "Expiring"), gone || days <= 7 ? NotificationPriority.high : NotificationPriority.medium,
        text(gone ? "notification.expired" : "notification.expiring", "@term." ~ target, name, days.to!string),
        text("notification.expiryText", isoDateText(validTo)), updatedAt, target, id);
    }

    foreach (c; repos.certificates.findAll(t))
      if (c.status == CertificateStatus.active)
        expiry("certificate", "certificate", c.id.value, c.name, c.validTo, c.updatedAt);
    foreach (c; repos.trustedCertificates.findAll(t))
      if (c.status == TrustedCertificateStatus.active)
        expiry("trusted", "trusted", c.id.value, c.subjectDn, c.validTo, c.updatedAt);
    size_t domainCount;
    foreach (d; repos.domains.findAll(t)) {
      domainCount++;
      if (d.isActive && d.activeCertificateId.isNull)
        items ~= Notification("withoutCertificate:" ~ d.id.value, "withoutCertificate", NotificationPriority.medium,
          text("notification.withoutCertificate", d.domainName), text("notification.withoutCertificateText"), d.updatedAt,
          "domain", d.id.value);
    }
    foreach (r; repos.dnsRecords.findAll(t))
      if (r.validationStatus == DnsValidationStatus.failed)
        items ~= Notification("dnsFailed:" ~ r.id.value ~ ":" ~ r.updatedAt.to!string, "dnsFailed",
          NotificationPriority.medium, text("notification.dnsFailed", r.hostname), r.value, r.updatedAt, "dns", r.id.value);
    foreach (c; repos.tlsConfigurations.findAll(t))
      if (c.isWeak)
        items ~= Notification("weakTls:" ~ c.id.value, "weakTls", NotificationPriority.low, text("notification.weakTls", c.name),
          text("notification.weakTlsText"), c.updatedAt, "tls", c.id.value);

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

          quota("domains", q.domains, domainCount);
          quota("certificates", q.certificates, repos.certificates.countAll(t));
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
