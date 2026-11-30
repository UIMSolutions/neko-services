/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.persistence.repositories.log_entries;

import std.algorithm : canFind, sort;
import std.array : array;
import std.string : indexOf;
import std.uni : toLower;
import neko.services.logging.domain;
import neko.services.logging.ports;
import neko.services.logging.persistence.mappers;
import neko.services.logging.persistence.records;

@safe:

/// Append-optimised in-memory log store.
///
/// Every tenant owns a bounded buffer (`capacityPerTenant`). When it is full
/// the oldest 10 % are evicted in one step (amortised O(1) appends). An id
/// index gives O(1) lookups; queries scan newest → oldest.
class MemoryLogEntryRepository : ILogEntryRepository, ISnapshotable {
  private struct Partition {
    LogEntry[] entries;
    /// id → position in entries
    size_t[string] index;

    void reindex() {
      index = null;
      foreach (i, ref e; entries)
        index[e.id.value] = i;
    }
  }

  private Partition[string] partitions;
  private size_t capacityPerTenant;
  private bool dirty;

  this(size_t capacityPerTenant = 100_000) {
    this.capacityPerTenant = capacityPerTenant < 10 ? 10 : capacityPerTenant;
  }

  void append(LogEntry entry) {
    auto p = &partitions.require(entry.tenantId.value, Partition.init);
    if (p.entries.length >= capacityPerTenant) {
      auto drop = capacityPerTenant / 10;
      p.entries = p.entries[drop .. $].dup;
      p.reindex();
    }
    p.index[entry.id.value] = p.entries.length;
    p.entries ~= entry;
    dirty = true;
  }

  bool tryFind(TenantId tenant, string id, out LogEntry entry) {
    if (auto p = tenant.value in partitions)
      if (auto pos = id in p.index) {
        entry = p.entries[*pos];
        return true;
      }
    return false;
  }

  Page!LogEntry query(TenantId tenant, const ref LogQuery q) {
    Page!LogEntry page;
    auto p = tenant.value in partitions;
    if (p is null)
      return page;

    auto text = q.text.toLower;
    auto exact = q.exactLevel.length > 0 ? q.exactLevel.toLogLevel(LogLevel.info) : LogLevel.init;
    auto minRank = rank(q.minLevel);

    bool matches(const ref LogEntry e) {
      if (q.exactLevel.length > 0) {
        if (e.level != exact)
          return false;
      } else if (rank(e.level) < minRank)
        return false;
      if (!q.streamId.isEmpty && e.streamId != q.streamId) return false;
      if (!q.traceId.isEmpty && e.traceId != q.traceId) return false;
      if (q.correlationId.length > 0 && e.correlationId != q.correlationId) return false;
      if (q.source.length > 0 && e.source != q.source) return false;
      if (q.componentName.length > 0 && e.componentName != q.componentName) return false;
      if (q.tag.length > 0 && !e.tags.canFind(q.tag)) return false;
      if (q.fromTime > 0 && e.timestamp < q.fromTime) return false;
      if (q.toTime > 0 && e.timestamp > q.toTime) return false;
      if (text.length > 0
          && e.message.toLower.indexOf(text) < 0
          && e.source.toLower.indexOf(text) < 0
          && e.componentName.toLower.indexOf(text) < 0)
        return false;
      return true;
    }

    size_t[] hits;
    foreach_reverse (i, ref e; p.entries)
      if (matches(e))
        hits ~= i;

    // producer timestamps may arrive out of order
    auto entries = p.entries;
    if (q.ascending)
      hits.sort!((a, b) => entries[a].timestamp < entries[b].timestamp);
    else
      hits.sort!((a, b) => entries[a].timestamp > entries[b].timestamp);

    page.total = hits.length;
    if (q.offset < hits.length) {
      auto end = q.offset + q.limit < hits.length ? q.offset + q.limit : hits.length;
      foreach (i; hits[q.offset .. end])
        page.items ~= entries[i];
    }
    return page;
  }

  size_t count(TenantId tenant) {
    if (auto p = tenant.value in partitions)
      return p.entries.length;
    return 0;
  }

  size_t countSince(TenantId tenant, long since, scope bool delegate(const ref LogEntry) @safe predicate) {
    auto p = tenant.value in partitions;
    if (p is null)
      return 0;
    size_t n;
    foreach_reverse (ref e; p.entries) {
      if (e.createdAt < since)
        break; // ingestion time is monotonic
      if (e.timestamp >= since && predicate(e))
        n++;
    }
    return n;
  }

  size_t[LogLevel] levelCounts(TenantId tenant, long since) {
    size_t[LogLevel] counts;
    if (auto p = tenant.value in partitions)
      foreach_reverse (ref e; p.entries) {
        if (e.createdAt < since)
          break;
        if (e.timestamp >= since)
          counts[e.level]++;
      }
    return counts;
  }

  size_t removeOlderThan(TenantId tenant, long cutoff) {
    auto p = tenant.value in partitions;
    if (p is null)
      return 0;
    auto before = p.entries.length;
    LogEntry[] kept;
    kept.reserve(before);
    foreach (ref e; p.entries)
      if (e.timestamp >= cutoff)
        kept ~= e;
    if (kept.length != before) {
      p.entries = kept;
      p.reindex();
      dirty = true;
    }
    return before - kept.length;
  }

  TenantId[] tenants() {
    TenantId[] list;
    foreach (t, ref p; partitions)
      if (p.entries.length > 0)
        list ~= TenantId(t);
    return list;
  }

  // ── ISnapshotable ──────────────────────────────────────────────────────
  string collectionName() const {
    return Collections.logEntries;
  }

  bool isDirty() const {
    return dirty;
  }

  string exportSnapshot() {
    LogEntry[] all;
    foreach (ref p; partitions)
      all ~= p.entries;
    dirty = false;
    return toSnapshot(all);
  }

  void importSnapshot(string content) {
    partitions = null;
    auto all = fromSnapshot!LogEntry(content);
    all.sort!((a, b) => a.createdAt < b.createdAt);
    foreach (e; all)
      append(e);
    dirty = false;
  }
}

///
unittest {
  auto repo = new MemoryLogEntryRepository(20);
  auto t = TenantId("t");
  foreach (i; 0 .. 25) {
    LogEntry e;
    e.id = LogEntryId("e" ~ cast(char)('a' + i));
    e.tenantId = t;
    e.timestamp = 1000 + i;
    e.createdAt = 1000 + i;
    e.level = i % 5 == 0 ? LogLevel.error : LogLevel.info;
    e.message = i % 2 == 0 ? "even Timeout" : "odd";
    repo.append(e);
  }
  // capacity 20: every overflow evicts the oldest 10 % (2) → entries 6 … 24 remain
  assert(repo.count(t) == 19);
  LogEntry found;
  assert(!repo.tryFind(t, "ea", found));
  assert(repo.tryFind(t, "ey", found) && found.timestamp == 1024);

  LogQuery q;
  q.text = "timeout";
  q.limit = 5;
  auto page = repo.query(t, q);
  assert(page.total == 10 && page.items.length == 5);
  assert(page.items[0].timestamp == 1024);

  q = LogQuery.init;
  q.minLevel = LogLevel.error;
  assert(repo.query(t, q).total == 3);

  assert(repo.countSince(t, 1020, (const ref LogEntry e) => true) == 5);
  assert(repo.levelCounts(t, 0)[LogLevel.error] == 3);
  assert(repo.removeOlderThan(t, 1010) == 4);
  assert(repo.count(t) == 15);

  auto copy = new MemoryLogEntryRepository(20);
  copy.importSnapshot(repo.exportSnapshot());
  assert(copy.count(t) == 15 && copy.tryFind(t, "ey", found));
}
