/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.persistence.repositories.tenant;

import std.array : array;
import neko.monitoring.domain;
import neko.monitoring.ports;
import neko.monitoring.persistence.mappers;

@safe:

/// In-memory, tenant-partitioned repository that can be snapshotted.
///
/// vibe.d runs all request handlers on one event-loop thread by default, so no
/// locking is required. Do not share instances across worker threads.
class MemoryTenantRepository(T) : ITenantRepository!T, ISnapshotable if (isTenantScoped!T) {
  protected T[string][string] data;
  protected bool dirty;
  private string collection;

  this(string collection) {
    this.collection = collection;
  }

  bool tryFind(TenantId tenant, string id, out T value) {
    if (auto bucket = tenant.value in data)
      if (auto v = id in *bucket) {
        value = *v;
        return true;
      }
    return false;
  }

  T[] findAll(TenantId tenant) {
    if (auto bucket = tenant.value in data)
      return bucket.values;
    return null;
  }

  size_t count(TenantId tenant) {
    if (auto bucket = tenant.value in data)
      return bucket.length;
    return 0;
  }

  void save(T value) {
    data[value.tenantId.value][value.id.value] = value;
    dirty = true;
  }

  bool remove(TenantId tenant, string id) {
    if (auto bucket = tenant.value in data)
      if (id in *bucket) {
        (*bucket).remove(id);
        dirty = true;
        return true;
      }
    return false;
  }

  size_t removeWhere(TenantId tenant, scope bool delegate(const ref T) @safe predicate) {
    auto bucket = tenant.value in data;
    if (bucket is null)
      return 0;
    string[] doomed;
    foreach (id, ref value; *bucket)
      if (predicate(value))
        doomed ~= id;
    foreach (id; doomed)
      (*bucket).remove(id);
    if (doomed.length > 0)
      dirty = true;
    return doomed.length;
  }

  TenantId[] tenants() {
    TenantId[] list;
    foreach (t, bucket; data)
      if (bucket.length > 0)
        list ~= TenantId(t);
    return list;
  }

  // ── ISnapshotable ──────────────────────────────────────────────────────
  string collectionName() const {
    return collection;
  }

  bool isDirty() const {
    return dirty;
  }

  string exportSnapshot() {
    T[] all;
    foreach (bucket; data)
      foreach (value; bucket)
        all ~= value;
    dirty = false;
    return toSnapshot(all);
  }

  void importSnapshot(string content) {
    data = null;
    foreach (value; fromSnapshot!T(content))
      data[value.tenantId.value][value.id.value] = value;
    dirty = false;
  }
}

///
unittest {
  auto repo = new MemoryTenantRepository!MonitoredResource("resources");
  MonitoredResource s;
  s.id = MonitoredResourceId("s1");
  s.tenantId = TenantId("t1");
  s.name = "app";
  repo.save(s);
  MonitoredResource found;
  assert(repo.tryFind(TenantId("t1"), "s1", found) && found.name == "app");
  assert(!repo.tryFind(TenantId("t2"), "s1", found));
  assert(repo.count(TenantId("t1")) == 1 && repo.isDirty);

  auto snapshot = repo.exportSnapshot();
  auto copy = new MemoryTenantRepository!MonitoredResource("resources");
  copy.importSnapshot(snapshot);
  assert(copy.count(TenantId("t1")) == 1);

  assert(repo.removeWhere(TenantId("t1"), (const ref MonitoredResource x) => x.name == "app") == 1);
  assert(!repo.remove(TenantId("t1"), "s1"));
}
