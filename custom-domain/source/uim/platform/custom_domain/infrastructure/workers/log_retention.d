/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Purges audit log entries beyond logRetentionDays, once an hour, for every tenant.
module uim.platform.custom_domain.infrastructure.workers.log_retention;

import core.time : hours;
import vibe.core.core : setTimer, Timer;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class LogRetentionWorker {
  protected IAuditLog auditLog;
  protected string[] delegate() @safe tenants;
  protected Timer timer;

  this(IAuditLog auditLog, string[] delegate() @safe tenants) {
    this.auditLog = auditLog;
    this.tenants = tenants;
  }

  void start() {
    timer = setTimer(1.hours, &tick, true);
  }

  void tick() nothrow {
    try {
      foreach (t; tenants())
        auditLog.purge(TenantId(t), UserId(systemActor));
    } catch (Exception e) {
      try
        logServiceEvent("error", "audit log purge failed", Json(["error": Json(e.msg)]));
      catch (Exception) {
      }
    }
  }
}
