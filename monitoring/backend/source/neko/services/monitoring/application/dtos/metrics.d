/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.application.dtos.metrics;

import neko.monitoring.domain;

@safe:

/// One data point sent by an agent. Empty unit / category are taken from the
/// metric definition of the same name (if any).
struct PushMetricRequest {
  string resourceId;
  string name;
  double value = 0;
  string unit;
  string category;
  string[string] labels;
  /// epoch millis; 0 = now
  long timestamp;
}

struct BatchError {
  size_t index;
  string message;
}

struct BatchResult {
  size_t accepted;
  size_t rejected;
  BatchError[] errors;
}
