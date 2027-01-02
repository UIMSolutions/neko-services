/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Background tasks (vibe.d timers on the event loop).
module neko.monitoring.infrastructure.workers;

import core.time : minutes, seconds;
import vibe.core.core : Timer, runTask, setTimer;
import vibe.core.log;
import neko.monitoring.ports;

@safe:

/// Periodically purges expired data.
class RetentionWorker {
  private IRetentionUseCase retention;
  private Timer timer;

  this(IRetentionUseCase retention) {
    this.retention = retention;
  }

  void start(int intervalMinutes) @trusted {
    if (intervalMinutes <= 0)
      return;
    timer = setTimer(intervalMinutes.minutes, () nothrow { runOnce(); }, true);
  }

  void runOnce() nothrow @trusted {
    try {
      foreach (r; retention.enforceAll())
        if (r.metricsRemoved + r.checkResultsRemoved + r.alertsRemoved + r.tokensRemoved > 0)
          logInfo("retention %s: removed %d metric points, %d check results, %d alerts, %d tokens", r.tenantId,
              r.metricsRemoved, r.checkResultsRemoved, r.alertsRemoved, r.tokensRemoved);
    } catch (Exception e) {
      logError("retention run failed: %s", e.msg);
    }
  }
}

/// Re-evaluates every alert rule periodically (catches series that stopped
/// reporting new points, and resolves recovered alerts).
class EvaluationWorker {
  private IAlertUseCase alerts;
  private Timer timer;

  this(IAlertUseCase alerts) {
    this.alerts = alerts;
  }

  void start(int intervalSeconds) @trusted {
    if (intervalSeconds <= 0)
      return;
    timer = setTimer(intervalSeconds.seconds, () nothrow {
      try
        alerts.evaluateAll();
      catch (Exception e)
        logError("rule evaluation failed: %s", e.msg);
    }, true);
  }
}

/// Executes due active health probes. Probes run in their own task so a slow
/// endpoint never blocks the timer; a run is skipped while the previous one is busy.
class ProbeWorker {
  private IHealthCheckUseCase checks;
  private Timer timer;
  private bool running;

  this(IHealthCheckUseCase checks) {
    this.checks = checks;
  }

  void start(int tickSeconds) @trusted {
    if (tickSeconds <= 0)
      return;
    timer = setTimer(tickSeconds.seconds, () nothrow {
      if (running)
        return;
      running = true;
      try {
        runTask(() nothrow {
          scope (exit)
            running = false;
          try {
            auto n = checks.runDue();
            if (n > 0)
              logDebug("executed %d health probes", n);
          } catch (Exception e) {
            logError("health probes failed: %s", e.msg);
          }
        });
      } catch (Exception e) {
        running = false;
      }
    }, true);
  }
}

/// Writes dirty repositories to the snapshot storage, and restores them on start.
class SnapshotWorker {
  private ISnapshotStorage storage;
  private ISnapshotable[] repositories;
  private Timer timer;

  this(ISnapshotStorage storage, ISnapshotable[] repositories) {
    this.storage = storage;
    this.repositories = repositories;
  }

  /// Load all collections; returns the number of collections restored.
  size_t restore() @trusted {
    size_t n;
    foreach (repo; repositories) {
      string content;
      try {
        if (storage.load(repo.collectionName, content)) {
          repo.importSnapshot(content);
          n++;
        }
      } catch (Exception e) {
        logError("cannot restore %s from %s: %s", repo.collectionName, storage.location, e.msg);
      }
    }
    return n;
  }

  void start(int intervalSeconds) @trusted {
    if (intervalSeconds <= 0)
      return;
    timer = setTimer(intervalSeconds.seconds, () nothrow { flush(); }, true);
  }

  /// Persist every dirty repository now.
  void flush() nothrow @trusted {
    foreach (repo; repositories) {
      try {
        if (repo.isDirty)
          storage.store(repo.collectionName, repo.exportSnapshot());
      } catch (Exception e) {
        logError("cannot persist %s: %s", repo.collectionName, e.msg);
      }
    }
  }
}
