/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The audit log: newest first, read only; entries older than the retention
/// (logRetentionDays) are purged on demand and by the housekeeping worker.
module uim.platform.custom_domain.application.usecases.logging;

import uim.platform.custom_domain.application;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

class AuditLogUseCase : CustomDomainInteractor, IAuditLog {
  this(CustomDomainRepositories repos, IClock clock, IAuditTrail audit, ICustomDomainUnitOfWork unitOfWork, CustomDomainPolicy policy) {
    super(repos, clock, audit, unitOfWork, policy);
  }

  LogEntry[] list(TenantId t) {
    auto entries = repos.logs.findAll(t);
    entries.reverse();
    return entries;
  }

  LogEntry get(TenantId t, LogEntryId id) {
    return required(repos.logs.findById(t, id), "logEntry", id.value);
  }

  PurgeResult purge(TenantId t, UserId actor) {
    PurgeResult r;
    auto days = repos.settingsOf(t).applyTo(policy).logRetentionDays;
    batch(() { r.entries = repos.logs.removeBefore(t, plusDays(now, -days)); });
    if (r.entries > 0)
      emit("log.purged", t, actor, t.value, [
          "entries": r.entries.to!string, "retentionDays": days.to!string
        ]);
    return r;
  }
}
