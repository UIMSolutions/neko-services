/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.usecases.traces;

import std.algorithm : canFind, sort, min, max;
import std.conv : to;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

class TraceService : ITraceUseCase {
  private ISpanRepository spans;
  private size_t maxBatchSize;

  this(ISpanRepository spans, size_t maxBatchSize = 1000) {
    this.spans = spans;
    this.maxBatchSize = maxBatchSize;
  }

  Span ingest(const Principal principal, IngestSpanRequest r) {
    principal.require(Scope.ingest);
    auto now = nowMillis();

    Span s;
    s.id = SpanId(r.spanId.length > 0 ? r.spanId : newId());
    s.tenantId = principal.tenantId;
    s.createdAt = now;
    s.updatedAt = now;
    s.createdBy = principal.userId;
    s.traceId = TraceId(r.traceId);
    s.parentSpanId = SpanId(r.parentSpanId);
    s.operationName = r.operationName;
    s.serviceName = r.serviceName;
    s.startTime = r.startTime > 0 ? r.startTime : now;
    s.endTime = r.endTime;
    s.durationMs = s.endTime > s.startTime ? s.endTime - s.startTime : 0;
    s.status = parseMember!SpanStatus(r.status, cast(SpanStatus) r.status);
    s.kind = parseMember!SpanKind(r.kind, cast(SpanKind) r.kind);
    s.attributes = r.attributes.dup;
    s.resourceAttributes = r.resourceAttributes.dup;
    foreach (ev; r.events)
      s.events ~= SpanEvent(ev.name, ev.timestamp, ev.attributes.dup);

    ensureValid(s);
    spans.save(s);
    return s;
  }

  BatchResult ingestBatch(const Principal principal, IngestSpanRequest[] requests) {
    principal.require(Scope.ingest);
    if (requests.length > maxBatchSize)
      throw new ValidationException("A batch may contain at most " ~ maxBatchSize.to!string ~ " spans");
    BatchResult result;
    foreach (i, r; requests) {
      try {
        result.ids ~= ingest(principal, r).id.value;
        result.accepted++;
      } catch (ValidationException e) {
        result.rejected++;
        result.errors ~= "[" ~ i.to!string ~ "] " ~ e.msg;
      }
    }
    return result;
  }

  Span[] trace(const Principal principal, string traceId) {
    principal.require(Scope.read);
    auto result = spans.findByTrace(principal.tenantId, TraceId(traceId));
    if (result.length == 0)
      throw new NotFoundException("Trace", traceId);
    result.sort!((a, b) => a.startTime < b.startTime);
    return result;
  }

  TraceSummary[] recentTraces(const Principal principal, size_t limit) {
    principal.require(Scope.read);
    limit = limit == 0 ? 50 : min(limit, 500);

    TraceSummary[string] byTrace;
    long[string] ends;
    foreach (s; spans.recent(principal.tenantId, limit * 50)) {
      auto key = s.traceId.value;
      auto t = key in byTrace;
      if (t is null) {
        byTrace[key] = TraceSummary(key);
        ends[key] = 0;
        t = key in byTrace;
        t.startTime = s.startTime;
      }
      t.spanCount++;
      if (s.status == SpanStatus.error)
        t.errorCount++;
      if (s.serviceName.length > 0 && !t.services.canFind(s.serviceName))
        t.services ~= s.serviceName;
      if (s.startTime <= t.startTime || s.parentSpanId.isEmpty) {
        if (s.parentSpanId.isEmpty || t.rootOperation.length == 0) {
          t.rootOperation = s.operationName;
          t.rootService = s.serviceName;
        }
      }
      t.startTime = min(t.startTime, s.startTime);
      ends[key] = max(ends[key], max(s.endTime, s.startTime + s.durationMs));
    }

    TraceSummary[] list;
    foreach (key, t; byTrace) {
      t.durationMs = ends[key] > t.startTime ? ends[key] - t.startTime : 0;
      list ~= t;
    }
    list.sort!((a, b) => a.startTime > b.startTime);
    return list.length > limit ? list[0 .. limit] : list;
  }
}
