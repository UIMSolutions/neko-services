/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Background tasks (vibe.d timers on the event loop).
module neko.services.documents.infrastructure.workers;

import core.time : minutes, seconds;
import vibe.core.core : Timer, setTimer;
import vibe.core.log;
import neko.services.documents.ports;

@safe:

/// Expires shares and purges refresh tokens periodically.
class MaintenanceWorker {
  private IMaintenanceUseCase maintenance;
  private Timer timer;

  this(IMaintenanceUseCase maintenance) {
    this.maintenance = maintenance;
  }

  void start(int intervalMinutes) @trusted {
    if (intervalMinutes <= 0)
      return;
    runOnce();
    timer = setTimer(intervalMinutes.minutes, () nothrow { runOnce(); }, true);
  }

  void runOnce() nothrow @trusted {
    try {
      auto r = maintenance.run();
      if (r.sharesExpired + r.tokensRemoved > 0)
        logInfo("maintenance: %d shares expired, %d refresh tokens removed", r.sharesExpired, r.tokensRemoved);
    } catch (Exception e) {
      logError("maintenance run failed: %s", e.msg);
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
