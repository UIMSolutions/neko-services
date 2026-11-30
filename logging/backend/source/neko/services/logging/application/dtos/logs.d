/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.dtos.logs;

import neko.services.logging.domain;

@safe:

struct IngestLogRequest {
  string streamId;
  /// route through this pipeline (processors + target stream)
  string pipelineId;
  /// epoch millis; 0 = now
  long timestamp;
  string level = "info";
  string source;
  string message;
  string[string] attributes;
  string traceId;
  string spanId;
  string requestId;
  string correlationId;
  string componentName;
  string spaceName;
  string orgName;
  string resourceType;
  string resourceId;
  string[] tags;
}

struct BatchResult {
  size_t accepted;
  size_t dropped;
  size_t rejected;
  string[] ids;
  string[] errors;
}
