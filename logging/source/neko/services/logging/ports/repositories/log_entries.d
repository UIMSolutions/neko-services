/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.ports.repositories.log_entries;

import neko.services.logging.domain;

@safe:

/// Append-optimised store for log entries.
interface ILogEntryRepository {
  void append(LogEntry entry);
  bool tryFind(TenantId tenant, string id, out LogEntry entry);
  Page!LogEntry query(TenantId tenant, const ref LogQuery query);
  size_t count(TenantId tenant);
  /// Number of entries since `since` (epoch millis) that satisfy `predicate`.
  size_t countSince(TenantId tenant, long since, scope bool delegate(const ref LogEntry) @safe predicate);
  /// Entries per level since `since`.
  size_t[LogLevel] levelCounts(TenantId tenant, long since);
  /// Delete entries with timestamp < cutoff; returns the number removed.
  size_t removeOlderThan(TenantId tenant, long cutoff);
  TenantId[] tenants();
}
