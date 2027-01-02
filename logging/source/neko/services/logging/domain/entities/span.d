/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.span;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

struct SpanEvent {
  string name;
  long timestamp;
  string[string] attributes;
}

/// One unit of work of a distributed trace.
struct Span {
  mixin TenantScoped!SpanId;

  TraceId traceId;
  SpanId parentSpanId;
  string operationName;
  string serviceName;
  long startTime;
  long endTime;
  long durationMs;
  SpanStatus status = SpanStatus.unset;
  SpanKind kind = SpanKind.internal;
  string[string] attributes;
  SpanEvent[] events;
  string[string] resourceAttributes;
}
