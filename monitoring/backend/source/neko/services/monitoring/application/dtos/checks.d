/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.application.dtos.checks;

@safe:

/// Result reported by an agent: either an explicit `status`, or a `value`
/// that is evaluated against the thresholds of the check.
struct RecordResultRequest {
  /// ok | warning | critical | unknown; empty = derive from value + thresholds
  string status;
  double value = 0;
  string message;
  int responseTimeMs;
  int httpStatusCode;
  /// epoch millis; 0 = now
  long executedAt;
}
