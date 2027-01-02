/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Background tasks (vibe.d timers on the event loop).
module neko.services.logging.infrastructure.workers;

import core.time : minutes, seconds;
import vibe.core.core : Timer, setTimer;
import vibe.core.log;
import neko.services.logging.ports;

@safe:

/// Periodically purges expired data according to the retention policies.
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
        if (r.logsRemoved + r.spansRemoved + r.alertsRemoved + r.tokensRemoved > 0)
          logInfo("retention %s: removed %d logs, %d spans, %d alerts, %d tokens", r.tenantId,
              r.logsRemoved, r.spansRemoved, r.alertsRemoved, r.tokensRemoved);
    } catch (Exception e) {
      logError("retention run failed: %s", e.msg);
    }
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
