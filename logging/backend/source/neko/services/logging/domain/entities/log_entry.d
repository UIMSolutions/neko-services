/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.log_entry;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

/// A single structured log record.
struct LogEntry {
  mixin TenantScoped!LogEntryId;

  LogStreamId streamId;
  /// When the event happened (epoch millis, set by the producer or on ingest).
  long timestamp;
  LogLevel level = LogLevel.info;
  string source;
  string message;
  string[string] attributes;
  TraceId traceId;
  SpanId spanId;
  string requestId;
  string correlationId;
  string componentName;
  string spaceName;
  string orgName;
  string resourceType;
  string resourceId;
  string[] tags;
}
