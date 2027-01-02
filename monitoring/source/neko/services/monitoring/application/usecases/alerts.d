/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Alert lifecycle, rule evaluation and notification.
///
/// One active alert exists per (rule, resource) or per health check; repeated
/// breaches increase `occurrences`, a higher severity escalates the alert and
/// notifies again. With `autoResolve` the alert is resolved by "system" once the
/// aggregated value is back to normal.
module neko.monitoring.application.usecases.alerts;

import std.algorithm : filter, sort;
import std.array : array;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

/// User id recorded for automatic resolutions.
enum systemUser = UserId("system");

class AlertService : IAlertUseCase {
  private IAlertRepository alerts;
  private IAlertRuleRepository rules;
  private INotificationChannelRepository channels;
  private IMetricRepository metrics;
  private INotifier notifier;
  /// consecutive breaching evaluations per "tenant|rule|resource" (volatile by design)
  private int[string] breachCounts;

  this(IAlertRepository alerts, IAlertRuleRepository rules, INotificationChannelRepository channels,
      IMetricRepository metrics, INotifier notifier) {
    this.alerts = alerts;
    this.rules = rules;
    this.channels = channels;
    this.metrics = metrics;
    this.notifier = notifier;
  }

  // ── user operations ────────────────────────────────────────────────────

  Alert[] list(const Principal principal, AlertFilter f) {
    principal.require(Scope.read);
    auto all = alerts.findAll(principal.tenantId);
    if (f.state == "active")
      all = all.filter!(a => a.isActive).array;
    else if (f.state.length > 0)
      all = all.filter!(a => cast(string) a.state == f.state).array;
    if (f.severity.length > 0)
      all = all.filter!(a => cast(string) a.severity == f.severity).array;
    if (f.resourceId.length > 0)
      all = all.filter!(a => a.resourceId.value == f.resourceId).array;
    if (f.source.length > 0)
      all = all.filter!(a => cast(string) a.source == f.source).array;
    all.sort!((a, b) => a.triggeredAt > b.triggeredAt);
    return all;
  }

  Alert get(const Principal principal, string id) {
    principal.require(Scope.read);
    return load(principal.tenantId, id);
  }

  Alert acknowledge(const Principal principal, string id) {
    principal.require(Scope.write);
    auto alert = load(principal.tenantId, id);
    alert.acknowledge(principal.userId, nowMillis());
    alerts.save(alert);
    return alert;
  }

  Alert resolve(const Principal principal, string id) {
    principal.require(Scope.write);
    auto alert = load(principal.tenantId, id);
    alert.resolve(principal.userId, nowMillis());
    alerts.save(alert);
    return alert;
  }

  void remove(const Principal principal, string id) {
    principal.require(Scope.write);
    if (!alerts.remove(principal.tenantId, id))
      throw new NotFoundException("Alert", id);
  }

  size_t evaluateNow(const Principal principal) {
    principal.require(Scope.write);
    return evaluateTenant(principal.tenantId, nowMillis());
  }

  // ── system operations ──────────────────────────────────────────────────

  size_t evaluateMetric(TenantId tenant, MonitoredResourceId resource, string name) {
    size_t n;
    auto now = nowMillis();
    foreach (rule; rules.findAll(tenant))
      if (rule.isEnabled && rule.metricName == name && rule.appliesTo(resource))
        n += evaluateRule(rule, resource, now) ? 1 : 0;
    return n;
  }

  size_t evaluateAll() {
    size_t n;
    auto now = nowMillis();
    foreach (tenant; rules.tenants())
      n += evaluateTenant(tenant, now);
    return n;
  }

  void raiseForCheck(const ref HealthCheck check, const ref HealthCheckResult result) {
    auto now = nowMillis();
    auto severity = result.status == CheckStatus.critical ? AlertSeverity.critical : AlertSeverity.warning;
    auto message = "Health check '" ~ check.name ~ "' is " ~ cast(string) result.status
      ~ (result.message.length > 0 ? ": " ~ result.message : "");

    Alert active;
    if (findActive(check.tenantId, (const ref Alert a) => a.source == AlertSource.healthCheck && a.checkId == check.id, active)) {
      bool escalated = severity.rank > active.severity.rank;
      active.occurrences++;
      active.lastSeenAt = now;
      active.updatedAt = now;
      active.currentValue = result.value;
      active.message = message;
      if (escalated)
        active.severity = severity;
      alerts.save(active);
      if (escalated)
        notify(active, check.channelIds);
      return;
    }

    Alert alert = newAlert(check.tenantId, now);
    alert.source = AlertSource.healthCheck;
    alert.checkId = check.id;
    alert.resourceId = check.resourceId;
    alert.ruleName = check.name;
    alert.currentValue = result.value;
    alert.thresholdValue = severity == AlertSeverity.critical ? check.criticalThreshold : check.warningThreshold;
    alert.operator_ = check.thresholdOperator;
    alert.severity = severity;
    alert.message = message;
    alerts.save(alert);
    notify(alert, check.channelIds);
  }

  void resolveForCheck(const ref HealthCheck check) {
    Alert active;
    if (findActive(check.tenantId, (const ref Alert a) => a.source == AlertSource.healthCheck && a.checkId == check.id, active)) {
      active.resolve(systemUser, nowMillis());
      alerts.save(active);
    }
  }

  // ── evaluation ─────────────────────────────────────────────────────────

  private size_t evaluateTenant(TenantId tenant, long now) {
    size_t n;
    foreach (rule; rules.findAll(tenant)) {
      if (!rule.isEnabled)
        continue;
      MonitoredResourceId[] targets = rule.resourceId.isEmpty
        ? metrics.resourcesReporting(tenant, rule.metricName, now - rule.evaluationPeriodSeconds * 1000L)
        : [rule.resourceId];
      foreach (resource; targets)
        n += evaluateRule(rule, resource, now) ? 1 : 0;
    }
    return n;
  }

  /// Evaluate one rule for one resource; true if an alert was raised or updated.
  private bool evaluateRule(const ref AlertRule rule, MonitoredResourceId resource, long now) {
    auto values = metrics.window(rule.tenantId, resource, rule.metricName,
        now - rule.evaluationPeriodSeconds * 1000L, now);
    if (values.length == 0)
      return false; // no data: no decision

    auto value = ThresholdEvaluator.aggregate(values, rule.aggregation);
    auto evaluation = ThresholdEvaluator.evaluate(value, rule);
    auto key = rule.tenantId.value ~ "|" ~ rule.id.value ~ "|" ~ resource.value;

    if (!evaluation.breached) {
      breachCounts.remove(key);
      if (rule.autoResolve) {
        Alert active;
        if (findActive(rule.tenantId, (const ref Alert a) => isRuleAlert(a, rule, resource), active)) {
          active.currentValue = value;
          active.resolve(systemUser, now);
          alerts.save(active);
        }
      }
      return false;
    }

    auto count = ++breachCounts.require(key, 0);
    if (count < rule.consecutiveBreaches)
      return false;

    Alert active;
    if (findActive(rule.tenantId, (const ref Alert a) => isRuleAlert(a, rule, resource), active)) {
      bool escalated = evaluation.severity.rank > active.severity.rank;
      active.occurrences++;
      active.lastSeenAt = now;
      active.updatedAt = now;
      active.currentValue = value;
      active.thresholdValue = evaluation.threshold;
      active.message = evaluation.message;
      if (escalated)
        active.severity = evaluation.severity;
      alerts.save(active);
      if (escalated)
        notify(active, rule.channelIds);
      return true;
    }

    Alert alert = newAlert(rule.tenantId, now);
    alert.source = AlertSource.metric;
    alert.ruleId = rule.id;
    alert.resourceId = resource;
    alert.ruleName = rule.name;
    alert.metricName = rule.metricName;
    alert.currentValue = value;
    alert.thresholdValue = evaluation.threshold;
    alert.operator_ = rule.operator_;
    alert.severity = evaluation.severity;
    alert.message = evaluation.message;
    alerts.save(alert);
    notify(alert, rule.channelIds);
    return true;
  }

  private static bool isRuleAlert(const ref Alert a, const ref AlertRule rule, MonitoredResourceId resource) {
    return a.source == AlertSource.metric && a.ruleId == rule.id && a.resourceId == resource;
  }

  private bool findActive(TenantId tenant, scope bool delegate(const ref Alert) @safe match, out Alert found) {
    foreach (a; alerts.findAll(tenant))
      if (a.isActive && match(a)) {
        found = a;
        return true;
      }
    return false;
  }

  private static Alert newAlert(TenantId tenant, long now) {
    Alert a;
    a.id = AlertId(newId());
    a.tenantId = tenant;
    a.createdBy = systemUser;
    a.createdAt = now;
    a.updatedAt = now;
    a.triggeredAt = now;
    a.lastSeenAt = now;
    return a;
  }

  private void notify(const ref Alert alert, const NotificationChannelId[] channelIds) {
    auto now = nowMillis();
    foreach (channelId; channelIds) {
      NotificationChannel channel;
      if (!channels.tryFind(alert.tenantId, channelId.value, channel) || channel.state == ChannelState.inactive)
        continue;
      if (alert.severity.rank < channel.minSeverity.rank)
        continue;
      auto result = notifier.deliver(channel, alert);
      channel.lastDeliveryAt = now;
      channel.lastError = result.success ? "" : result.error;
      channel.state = result.success ? ChannelState.active : ChannelState.error;
      channels.save(channel);
    }
  }

  private Alert load(TenantId tenant, string id) {
    Alert alert;
    if (!alerts.tryFind(tenant, id, alert))
      throw new NotFoundException("Alert", id);
    return alert;
  }
}
