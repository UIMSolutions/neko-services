/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Metric ingestion (single + batch), queries, summaries. Every accepted data
/// point triggers the evaluation of the alert rules watching its series.
module neko.monitoring.application.usecases.metrics;

import std.string : strip;
import std.uni : sicmp;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

/// Accept timestamps at most this far in the future (clock skew of agents).
enum long maxFutureSkewMillis = 5 * millisPerMinute;

class MetricService : IMetricUseCase {
  private IMetricRepository metrics;
  private IMetricDefinitionRepository definitions;
  private IMonitoredResourceRepository resources;
  private IAlertUseCase alerts;
  private size_t maxBatchSize;
  private int retentionDays;

  this(IMetricRepository metrics, IMetricDefinitionRepository definitions, IMonitoredResourceRepository resources,
      IAlertUseCase alerts, size_t maxBatchSize, int retentionDays) {
    this.metrics = metrics;
    this.definitions = definitions;
    this.resources = resources;
    this.alerts = alerts;
    this.maxBatchSize = maxBatchSize;
    this.retentionDays = retentionDays;
  }

  Metric push(const Principal principal, PushMetricRequest request) {
    principal.require(Scope.ingest);
    auto point = accept(principal, request, nowMillis());
    alerts.evaluateMetric(point.tenantId, point.resourceId, point.name);
    return point;
  }

  BatchResult pushBatch(const Principal principal, PushMetricRequest[] requests) {
    principal.require(Scope.ingest);
    if (requests.length > maxBatchSize) {
      import std.conv : to;

      throw new ValidationException("A batch may contain at most " ~ maxBatchSize.to!string ~ " data points");
    }
    BatchResult result;
    bool[string] series; // evaluate each touched series once
    auto now = nowMillis();
    foreach (i, r; requests) {
      try {
        auto p = accept(principal, r, now);
        series[p.resourceId.value ~ "\n" ~ p.name] = true;
        result.accepted++;
      } catch (ValidationException e) {
        result.rejected++;
        result.errors ~= BatchError(i, e.msg);
      } catch (NotFoundException e) {
        result.rejected++;
        result.errors ~= BatchError(i, e.msg);
      }
    }
    foreach (key; series.byKey) {
      import std.string : indexOf;

      auto nl = key.indexOf('\n');
      alerts.evaluateMetric(principal.tenantId, MonitoredResourceId(key[0 .. nl]), key[nl + 1 .. $]);
    }
    return result;
  }

  Page!Metric query(const Principal principal, MetricQuery query) {
    principal.require(Scope.read);
    if (query.limit == 0 || query.limit > 10_000)
      query.limit = 10_000;
    return metrics.query(principal.tenantId, query);
  }

  Metric get(const Principal principal, string id) {
    principal.require(Scope.read);
    Metric m;
    if (!metrics.tryFind(principal.tenantId, id, m))
      throw new NotFoundException("Metric", id);
    return m;
  }

  MetricSummary summary(const Principal principal, string resourceId, string name, long fromTime, long toTime) {
    principal.require(Scope.read);
    if (resourceId.strip.length == 0 || name.strip.length == 0)
      throw new ValidationException("resourceId and name are required");
    auto now = nowMillis();
    if (toTime <= 0)
      toTime = now;
    if (fromTime <= 0)
      fromTime = toTime - 60 * millisPerMinute;
    if (fromTime > toTime)
      throw new ValidationException("from must not be after to");

    auto values = metrics.window(principal.tenantId, MonitoredResourceId(resourceId), name, fromTime, toTime);
    MetricSummary s;
    s.name = name;
    s.resourceId = resourceId;
    s.fromTime = fromTime;
    s.toTime = toTime;
    s.count = values.length;
    if (values.length > 0) {
      s.min = ThresholdEvaluator.aggregate(values, AggregationMethod.min);
      s.max = ThresholdEvaluator.aggregate(values, AggregationMethod.max);
      s.sum = ThresholdEvaluator.aggregate(values, AggregationMethod.sum);
      s.avg = ThresholdEvaluator.aggregate(values, AggregationMethod.average);
      s.last = values[$ - 1];
    }
    return s;
  }

  Metric[] latest(const Principal principal, string resourceId) {
    principal.require(Scope.read);
    return metrics.latest(principal.tenantId, MonitoredResourceId(resourceId));
  }

  /// Validate, enrich from the definition, store; updates resource.lastSeenAt.
  private Metric accept(const Principal principal, const ref PushMetricRequest r, long now) {
    MonitoredResource resource;
    if (!resources.tryFind(principal.tenantId, r.resourceId.strip, resource))
      throw new NotFoundException("Monitored resource", r.resourceId);

    Metric m;
    m.id = MetricId(newId());
    m.tenantId = principal.tenantId;
    m.createdBy = principal.userId;
    m.createdAt = now;
    m.updatedAt = now;
    m.resourceId = resource.id;
    m.name = r.name.strip;
    m.value = r.value;
    m.labels = cast(string[string]) r.labels.dup;
    m.timestamp = r.timestamp > 0 ? r.timestamp : now;

    string[] errors;
    if (r.unit.length > 0 && !isMember!MetricUnit(r.unit))
      errors ~= "unit must be one of: " ~ joinValues!MetricUnit;
    if (r.category.length > 0 && !isMember!MetricCategory(r.category))
      errors ~= "category must be one of: " ~ joinValues!MetricCategory;
    if (m.timestamp > now + maxFutureSkewMillis)
      errors ~= "timestamp lies more than 5 minutes in the future";
    if (m.timestamp < now - retentionDays * millisPerDay)
      errors ~= "timestamp is older than the metric retention period";
    if (errors.length > 0)
      throw new ValidationException(errors);

    m.unit = parseMember!MetricUnit(r.unit, MetricUnit.none);
    m.category = parseMember!MetricCategory(r.category, MetricCategory.custom);
    foreach (d; definitions.findAll(principal.tenantId)) {
      if (sicmp(d.name, m.name) != 0)
        continue;
      if (!d.isEnabled)
        throw new ValidationException("Metric definition '" ~ d.name ~ "' is disabled");
      m.definitionId = d.id;
      if (r.unit.length == 0)
        m.unit = d.unit;
      if (r.category.length == 0)
        m.category = d.category;
      break;
    }
    ensureValid(m);
    metrics.append(m);

    if (m.timestamp > resource.lastSeenAt) {
      resource.lastSeenAt = m.timestamp;
      resources.save(resource);
    }
    return m;
  }

  private static string joinValues(E)() {
    import std.array : join;

    return memberValues!E.join(", ");
  }
}
