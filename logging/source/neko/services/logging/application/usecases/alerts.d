/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.usecases.alerts;

import std.algorithm : filter, sort;
import std.array : array;
import std.conv : to;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

/// Alert lifecycle and rule evaluation on ingest.
class AlertService : IAlertUseCase {
  private IAlertRepository alerts;
  private IAlertRuleRepository rules;
  private INotificationChannelRepository channels;
  private ILogEntryRepository logs;
  private INotifier notifier;
  private AlertEvaluator evaluator;

  this(IAlertRepository alerts, IAlertRuleRepository rules, INotificationChannelRepository channels,
      ILogEntryRepository logs, INotifier notifier) {
    this.alerts = alerts;
    this.rules = rules;
    this.channels = channels;
    this.logs = logs;
    this.notifier = notifier;
    this.evaluator = new AlertEvaluator;
  }

  Alert[] list(const Principal principal, string state) {
    principal.require(Scope.read);
    auto all = alerts.findAll(principal.tenantId);
    if (state == "active")
      all = all.filter!(a => a.isActive).array;
    else if (state.length > 0)
      all = all.filter!(a => cast(string) a.state == state).array;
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

  void evaluate(const ref LogEntry entry) {
    foreach (rule; rules.findAll(entry.tenantId)) {
      if (!evaluator.matches(entry, rule))
        continue;

      if (rule.condition == AlertCondition.threshold) {
        auto since = entry.timestamp - rule.evaluationWindowSeconds * 1000L;
        auto count = logs.countSince(entry.tenantId, since, (const ref LogEntry e) => evaluator.matches(e, rule));
        if (!AlertEvaluator.thresholdReached(rule, count))
          continue;
      }
      raise(rule, entry);
    }
  }

  private void raise(const ref AlertRule rule, const ref LogEntry entry) {
    auto now = nowMillis();
    if (rule.suppressWhileOpen) {
      foreach (open; alerts.findAll(entry.tenantId)) {
        if (open.ruleId == rule.id && open.isActive) {
          open.matchCount++;
          open.lastMatchAt = now;
          open.updatedAt = now;
          alerts.save(open);
          return;
        }
      }
    }

    Alert alert;
    alert.id = AlertId(newId());
    alert.tenantId = entry.tenantId;
    alert.createdAt = now;
    alert.updatedAt = now;
    alert.ruleId = rule.id;
    alert.ruleName = rule.name;
    alert.severity = rule.severity;
    alert.message = rule.name ~ ": " ~ (entry.message.length > 300 ? entry.message[0 .. 300] ~ "…" : entry.message);
    alert.matchCount = 1;
    alert.sampleLogEntryId = entry.id;
    alert.triggeredAt = now;
    alert.lastMatchAt = now;
    alerts.save(alert);

    foreach (channelId; rule.channelIds) {
      NotificationChannel channel;
      if (!channels.tryFind(entry.tenantId, channelId.value, channel) || channel.state == ChannelState.inactive)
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
