/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.dtos.traces;

import neko.services.logging.domain;

@safe:

struct IngestSpanEvent {
  string name;
  long timestamp;
  string[string] attributes;
}

struct IngestSpanRequest {
  /// optional; generated when empty
  string spanId;
  string traceId;
  string parentSpanId;
  string operationName;
  string serviceName;
  long startTime;
  long endTime;
  string status = "unset";
  string kind = "internal";
  string[string] attributes;
  IngestSpanEvent[] events;
  string[string] resourceAttributes;
}

/// Aggregated view of one trace.
struct TraceSummary {
  string traceId;
  string rootOperation;
  string rootService;
  string[] services;
  size_t spanCount;
  size_t errorCount;
  long startTime;
  long durationMs;
}
