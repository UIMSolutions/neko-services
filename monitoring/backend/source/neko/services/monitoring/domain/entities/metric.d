/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.domain.entities.metric;

import neko.monitoring.domain.entities.base;
import neko.monitoring.domain.enumerations;
import neko.monitoring.domain.types;

@safe:

/// A single metric data point.
struct Metric {
  mixin TenantScoped!MetricId;

  MonitoredResourceId resourceId;
  MetricDefinitionId definitionId;
  string name;
  double value = 0;
  MetricUnit unit = MetricUnit.none;
  MetricCategory category = MetricCategory.custom;
  string[string] labels;
  /// Measurement time (epoch millis); `createdAt` is the ingestion time.
  long timestamp;
}
