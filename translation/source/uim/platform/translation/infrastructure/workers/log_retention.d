/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Purges audit log entries beyond logRetentionDays, once an hour, for every tenant.
module uim.platform.translation.infrastructure.workers.log_retention;

import core.time : hours;
import vibe.core.core : setTimer, Timer;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.ports;
import uim.platform.translation.support;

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
