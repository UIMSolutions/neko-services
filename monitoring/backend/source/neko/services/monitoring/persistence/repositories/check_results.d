/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.persistence.repositories.check_results;

import std.algorithm : filter, sort;
import std.array : array;
import neko.monitoring.domain;
import neko.monitoring.ports;
import neko.monitoring.persistence.mappers;
import neko.monitoring.persistence.records;

@safe:

/// In-memory result history, bounded per check (oldest dropped).
class MemoryHealthCheckResultRepository : IHealthCheckResultRepository, ISnapshotable {
  /// tenant → check → results (oldest first)
  private HealthCheckResult[][string][string] data;
  private size_t perCheck;
  private bool dirty;

  this(size_t perCheck) {
    this.perCheck = perCheck < 1 ? 1 : perCheck;
  }

  void append(HealthCheckResult r) {
    auto byCheck = &data.require(r.tenantId.value, null);
    auto list = &(*byCheck).require(r.checkId.value, null);
    *list ~= r;
    if (list.length > perCheck)
      *list = (*list)[$ - perCheck .. $].dup;
    dirty = true;
  }

  HealthCheckResult[] recent(TenantId tenant, HealthCheckId check, size_t limit) {
    HealthCheckResult[] out_;
    if (auto byCheck = tenant.value in data)
      if (auto list = check.value in *byCheck)
        foreach_reverse (r; *list) {
          if (out_.length >= limit)
            break;
          out_ ~= r;
        }
    return out_;
  }

  HealthCheckResult[] recentAll(TenantId tenant, size_t limit) {
    HealthCheckResult[] all;
    if (auto byCheck = tenant.value in data)
      foreach (list; *byCheck)
        all ~= list;
    all.sort!((a, b) => a.executedAt > b.executedAt);
    return all.length > limit ? all[0 .. limit] : all;
  }

  size_t count(TenantId tenant) {
    size_t n;
    if (auto byCheck = tenant.value in data)
      foreach (list; *byCheck)
        n += list.length;
    return n;
  }

  size_t removeOlderThan(TenantId tenant, long cutoff) {
    size_t n;
    if (auto byCheck = tenant.value in data)
      foreach (ref list; *byCheck) {
        auto before = list.length;
        list = list.filter!(r => r.executedAt >= cutoff).array;
        n += before - list.length;
      }
    if (n > 0)
      dirty = true;
    return n;
  }

  size_t removeForCheck(TenantId tenant, HealthCheckId check) {
    if (auto byCheck = tenant.value in data)
      if (auto list = check.value in *byCheck) {
        auto n = list.length;
        (*byCheck).remove(check.value);
        dirty = true;
        return n;
      }
    return 0;
  }

  TenantId[] tenants() {
    TenantId[] list;
    foreach (t, byCheck; data)
      if (byCheck.length > 0)
        list ~= TenantId(t);
    return list;
  }

  // ── ISnapshotable ──────────────────────────────────────────────────────
  string collectionName() const {
    return Collections.checkResults;
  }

  bool isDirty() const {
    return dirty;
  }

  string exportSnapshot() {
    HealthCheckResult[] all;
    foreach (byCheck; data)
      foreach (list; byCheck)
        all ~= list;
    dirty = false;
    return toSnapshot(all);
  }

  void importSnapshot(string content) {
    data = null;
    auto all = fromSnapshot!HealthCheckResult(content);
    all.sort!((a, b) => a.executedAt < b.executedAt);
    foreach (r; all)
      append(r);
    dirty = false;
  }
}

///
unittest {
  auto repo = new MemoryHealthCheckResultRepository(3);
  auto t = TenantId("t");
  foreach (i; 0 .. 5) {
    HealthCheckResult r;
    r.tenantId = t;
    r.checkId = HealthCheckId(i < 4 ? "c1" : "c2");
    r.executedAt = 100 + i;
    repo.append(r);
  }
  assert(repo.count(t) == 4, "c1 bounded to 3");
  auto recent = repo.recent(t, HealthCheckId("c1"), 10);
  assert(recent.length == 3 && recent[0].executedAt == 103);
  assert(repo.recentAll(t, 2)[0].executedAt == 104);
  assert(repo.removeOlderThan(t, 103) == 2);
  assert(repo.removeForCheck(t, HealthCheckId("c2")) == 1 && repo.count(t) == 1);
}
