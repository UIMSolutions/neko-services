/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.infrastructure.workers.retention_worker;

import core.time : minutes;
import vibe.core.core : setTimer, Timer;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.infrastructure;

@safe:

/// Background task: enforces retention from time to time, inside the event loop.
class RetentionWorker {
  protected IEnforceRetentionUseCase useCase;
  protected TenantId[]delegate() @safe tenants;
  protected Timer timer;

  this(IEnforceRetentionUseCase useCase, TenantId[]delegate() @safe tenants) {
    this.useCase = useCase;
    this.tenants = tenants;
  }

  /// Does nothing if intervalMinutes <= 0.
  void start(int intervalMinutes) {
    if (intervalMinutes <= 0)
      return;
    timer = setTimer(intervalMinutes.minutes, () nothrow @safe { runOnce(); }, true);
    logInfo("auditlog: retention worker runs every %d min", intervalMinutes);
  }

  void runOnce() nothrow {
    try {
      foreach (t; tenants())
        try
          logInfo("auditlog: retention %s: %s", t.idText, useCase.enforce(t).message);
        catch (Exception e) // one tenant's problem must not stop the others
          logError("auditlog: retention %s failed: %s", t.idText, e.msg);
    } catch (Exception e)
      logError("auditlog: retention run failed: %s", e.msg);
  }

  void stop() {
    if (timer)
      timer.stop();
  }
}
