/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.ports.repositories.metrics;

import neko.monitoring.domain;

@safe:

/// Append-optimised time-series store for metric data points.
interface IMetricRepository {
  void append(Metric point);
  bool tryFind(TenantId tenant, string id, out Metric point);
  Page!Metric query(TenantId tenant, const ref MetricQuery query);
  /// Values of one series with `from <= timestamp <= to`, oldest first.
  double[] window(TenantId tenant, MonitoredResourceId resource, string name, long from, long to);
  /// The newest point of every metric name of a resource.
  Metric[] latest(TenantId tenant, MonitoredResourceId resource);
  /// Resources that reported `name` since `since` (epoch millis).
  MonitoredResourceId[] resourcesReporting(TenantId tenant, string name, long since);
  size_t count(TenantId tenant);
  size_t countSince(TenantId tenant, long since);
  size_t removeOlderThan(TenantId tenant, long cutoff);
  size_t removeForResource(TenantId tenant, MonitoredResourceId resource);
  TenantId[] tenants();
}
