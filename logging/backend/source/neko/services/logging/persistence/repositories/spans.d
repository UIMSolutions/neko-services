/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.persistence.repositories.spans;

import std.algorithm : filter, sort;
import std.array : array;
import neko.services.logging.domain;
import neko.services.logging.ports;
import neko.services.logging.persistence.records;
import neko.services.logging.persistence.repositories.tenant;

@safe:

class MemorySpanRepository : MemoryTenantRepository!Span, ISpanRepository {
  this() {
    super(Collections.spans);
  }

  Span[] findByTrace(TenantId tenant, TraceId traceId) {
    return findAll(tenant).filter!(s => s.traceId == traceId).array;
  }

  Span[] recent(TenantId tenant, size_t limit) {
    auto all = findAll(tenant);
    all.sort!((a, b) => a.startTime > b.startTime);
    return all.length > limit ? all[0 .. limit] : all;
  }
}
