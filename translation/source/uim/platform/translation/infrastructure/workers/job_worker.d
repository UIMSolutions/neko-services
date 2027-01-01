/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Processes the pending translation jobs of every active tenant.
module uim.platform.translation.infrastructure.workers.job_worker;

import core.time : seconds;
import vibe.core.core : setTimer, Timer;
import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

/// Most jobs of one tenant in one run, so that no tenant blocks the others.
enum size_t jobsPerTenantAndRun = 20;

class JobWorker {
  protected IManageJobs jobs;
  protected string[] delegate() @safe tenants;
  protected Timer timer;
  private bool running, stopped;

  this(IManageJobs jobs, string[] delegate() @safe tenants) {
    this.jobs = jobs;
    this.tenants = tenants;
  }

  /// 0 switches the worker off.
  void start(long intervalSeconds) {
    if (intervalSeconds > 0)
      timer = setTimer(intervalSeconds.seconds, &tick, true);
  }

  /// Takes no more jobs. The running one goes on, see isRunning.
  void stop() {
    if (timer)
      timer.stop();
    stopped = true;
  }

  bool isRunning() const {
    return running;
  }

  void tick() nothrow {
    if (running) // the former run still waits for the provider
      return;
    running = true;
    scope (exit)
      running = false;
    try
      foreach (t; tenants()) {
        if (stopped)
          break;
        jobs.processPending(TenantId(t), jobsPerTenantAndRun, Caller.system(systemActor));
      }
    catch (Exception e)
      try
        logServiceEvent("error", "job worker failed", Json(["error": Json(e.msg)]));
      catch (Exception) {
      }
  }
}
