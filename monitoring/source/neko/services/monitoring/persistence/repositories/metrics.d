/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.persistence.repositories.metrics;

import std.algorithm : filter, map, sort;
import std.array : array;
import neko.monitoring.domain;
import neko.monitoring.ports;
import neko.monitoring.persistence.mappers;
import neko.monitoring.persistence.records;

@safe:

/// In-memory, tenant-partitioned ring buffer of metric data points.
///
/// Points are kept in arrival order; when a tenant exceeds `capacity` the
/// oldest points are dropped (amortised: trimmed in chunks of 10 %).
class MemoryMetricRepository : IMetricRepository, ISnapshotable {
  private Metric[][string] data;
  private size_t capacity;
  private bool dirty;

  this(size_t capacity) {
    this.capacity = capacity < 10 ? 10 : capacity;
  }

  void append(Metric point) {
    auto bucket = &data.require(point.tenantId.value, null);
    *bucket ~= point;
    if (bucket.length > capacity + capacity / 10)
      *bucket = (*bucket)[$ - capacity .. $].dup;
    dirty = true;
  }

  bool tryFind(TenantId tenant, string id, out Metric point) {
    if (auto bucket = tenant.value in data)
      foreach_reverse (ref m; *bucket)
        if (m.id.value == id) {
          point = m;
          return true;
        }
    return false;
  }

  Page!Metric query(TenantId tenant, const ref MetricQuery q) {
    Page!Metric page;
    auto bucket = tenant.value in data;
    if (bucket is null)
      return page;
    auto hits = (*bucket).filter!(m => matches(m, q.resourceId, q.name, q.fromTime, q.toTime)).array;
    if (q.ascending)
      hits.sort!((a, b) => a.timestamp < b.timestamp);
    else
      hits.sort!((a, b) => a.timestamp > b.timestamp);
    page.total = hits.length;
    if (q.offset < hits.length) {
      auto end = q.offset + q.limit < hits.length ? q.offset + q.limit : hits.length;
      page.items = hits[q.offset .. end];
    }
    return page;
  }

  double[] window(TenantId tenant, MonitoredResourceId resource, string name, long from, long to) {
    auto bucket = tenant.value in data;
    if (bucket is null)
      return null;
    auto hits = (*bucket).filter!(m => matches(m, resource, name, from, to)).array;
    hits.sort!((a, b) => a.timestamp < b.timestamp);
    return hits.map!(m => m.value).array;
  }

  Metric[] latest(TenantId tenant, MonitoredResourceId resource) {
    Metric[string] newest;
    if (auto bucket = tenant.value in data)
      foreach (ref m; *bucket)
        if (m.resourceId == resource) {
          auto p = m.name in newest;
          if (p is null || p.timestamp <= m.timestamp)
            newest[m.name] = m;
        }
    return newest.values;
  }

  MonitoredResourceId[] resourcesReporting(TenantId tenant, string name, long since) {
    bool[string] seen;
    MonitoredResourceId[] list;
    if (auto bucket = tenant.value in data)
      foreach (ref m; *bucket)
        if (m.name == name && m.timestamp >= since && m.resourceId.value !in seen) {
          seen[m.resourceId.value] = true;
          list ~= m.resourceId;
        }
    return list;
  }

  size_t count(TenantId tenant) {
    if (auto bucket = tenant.value in data)
      return bucket.length;
    return 0;
  }

  size_t countSince(TenantId tenant, long since) {
    size_t n;
    if (auto bucket = tenant.value in data)
      foreach (ref m; *bucket)
        if (m.timestamp >= since)
          n++;
    return n;
  }

  size_t removeOlderThan(TenantId tenant, long cutoff) {
    return removeIf(tenant, (const ref Metric m) => m.timestamp < cutoff);
  }

  size_t removeForResource(TenantId tenant, MonitoredResourceId resource) {
    return removeIf(tenant, (const ref Metric m) => m.resourceId == resource);
  }

  TenantId[] tenants() {
    TenantId[] list;
    foreach (t, bucket; data)
      if (bucket.length > 0)
        list ~= TenantId(t);
    return list;
  }

  private size_t removeIf(TenantId tenant, scope bool delegate(const ref Metric) @safe doomed) {
    auto bucket = tenant.value in data;
    if (bucket is null)
      return 0;
    auto before = bucket.length;
    *bucket = (*bucket).filter!(m => !doomed(m)).array;
    auto removed = before - bucket.length;
    if (removed > 0)
      dirty = true;
    return removed;
  }

  private static bool matches(const ref Metric m, MonitoredResourceId resource, string name, long from, long to) {
    return (resource.isEmpty || m.resourceId == resource) && (name.length == 0 || m.name == name)
      && (from <= 0 || m.timestamp >= from) && (to <= 0 || m.timestamp <= to);
  }

  // ── ISnapshotable ──────────────────────────────────────────────────────
  string collectionName() const {
    return Collections.metrics;
  }

  bool isDirty() const {
    return dirty;
  }

  string exportSnapshot() {
    Metric[] all;
    foreach (bucket; data)
      all ~= bucket;
    dirty = false;
    return toSnapshot(all);
  }

  void importSnapshot(string content) {
    data = null;
    foreach (m; fromSnapshot!Metric(content))
      data.require(m.tenantId.value, null) ~= m;
    foreach (ref bucket; data)
      bucket.sort!((a, b) => a.timestamp < b.timestamp);
    dirty = false;
  }
}

///
unittest {
  auto repo = new MemoryMetricRepository(10);
  auto t = TenantId("t");
  auto r1 = MonitoredResourceId("r1");
  foreach (i; 0 .. 15) {
    Metric m;
    m.id = MetricId("m" ~ cast(char)('a' + i));
    m.tenantId = t;
    m.resourceId = r1;
    m.name = i % 2 ? "cpu" : "mem";
    m.value = i;
    m.timestamp = 1000 + i;
    repo.append(m);
  }
  // trimmed to the newest 10 whenever 110 % (11) is exceeded: after 15 appends 11 remain (4 … 14)
  assert(repo.count(t) == 11);
  assert(repo.window(t, r1, "cpu", 1000, 2000) == [5.0, 7, 9, 11, 13]);
  auto latest = repo.latest(t, r1);
  assert(latest.length == 2);
  MetricQuery q;
  q.name = "mem";
  q.limit = 2;
  auto page = repo.query(t, q);
  assert(page.total == 6 && page.items.length == 2 && page.items[0].value == 14);
  assert(repo.resourcesReporting(t, "cpu", 0) == [r1]);
  assert(repo.countSince(t, 1012) == 3);

  auto copy = new MemoryMetricRepository(10);
  copy.importSnapshot(repo.exportSnapshot());
  assert(copy.count(t) == 11);
  assert(repo.removeOlderThan(t, 1010) == 6 && repo.count(t) == 5);
  assert(repo.removeForResource(t, r1) == 5);
}
