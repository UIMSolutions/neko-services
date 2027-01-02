/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Aggregated KPIs for the overview page and the resource object page.
module neko.monitoring.application.usecases.dashboard;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.uni : sicmp;
import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

class DashboardService : IDashboardUseCase {
  private IMonitoredResourceRepository resources;
  private IHealthCheckRepository checks;
  private IAlertRepository alerts;
  private IAlertRuleRepository rules;
  private IMetricDefinitionRepository definitions;
  private IMetricRepository metrics;
  private INotificationChannelRepository channels;
  private IUserRepository users;

  this(IMonitoredResourceRepository resources, IHealthCheckRepository checks, IAlertRepository alerts,
      IAlertRuleRepository rules, IMetricDefinitionRepository definitions, IMetricRepository metrics,
      INotificationChannelRepository channels, IUserRepository users) {
    this.resources = resources;
    this.checks = checks;
    this.alerts = alerts;
    this.rules = rules;
    this.definitions = definitions;
    this.metrics = metrics;
    this.channels = channels;
    this.users = users;
  }

  DashboardDto summary(const Principal principal) {
    principal.require(Scope.read);
    auto tenant = principal.tenantId;
    auto now = nowMillis();

    DashboardDto d;
    d.tenantId = tenant.value;
    d.generatedAt = now;

    auto allChecks = checks.findAll(tenant);
    auto allAlerts = alerts.findAll(tenant);
    foreach (c; allChecks) {
      d.totalChecks++;
      if (c.isEnabled)
        d.enabledChecks++;
      if (c.isEnabled && HealthEvaluator.isFailing(c.lastStatus))
        d.failingChecks++;
    }
    foreach (a; allAlerts) {
      if (a.state == AlertState.open)
        d.openAlerts++;
      if (a.state == AlertState.acknowledged)
        d.acknowledgedAlerts++;
      if (a.isActive && a.severity.rank >= AlertSeverity.critical.rank)
        d.criticalAlerts++;
    }

    foreach (r; resources.findAll(tenant)) {
      d.totalResources++;
      final switch (r.health) {
      case CheckStatus.ok: d.healthyResources++; break;
      case CheckStatus.warning: d.warningResources++; break;
      case CheckStatus.critical: d.criticalResources++; break;
      case CheckStatus.unknown:
      case CheckStatus.disabled: d.unknownResources++; break;
      }
      ResourceHealthDto h;
      h.id = r.id.value;
      h.name = r.name;
      h.resourceType = cast(string) r.resourceType;
      h.state = cast(string) r.state;
      h.health = cast(string) r.health;
      h.lastSeenAt = r.lastSeenAt;
      foreach (c; allChecks)
        if (c.resourceId == r.id) {
          h.checks++;
          if (c.isEnabled && HealthEvaluator.isFailing(c.lastStatus))
            h.failingChecks++;
        }
      h.activeAlerts = allAlerts.count!(a => a.isActive && a.resourceId == r.id);
      d.resources ~= h;
    }
    // worst first, then by name
    d.resources.sort!((a, b) => healthOrder(a.health) != healthOrder(b.health)
        ? healthOrder(a.health) > healthOrder(b.health) : sicmp(a.name, b.name) < 0);

    auto ruleList = rules.findAll(tenant);
    d.totalAlertRules = ruleList.length;
    d.enabledAlertRules = ruleList.count!(r => r.isEnabled);
    d.totalMetricDefinitions = definitions.count(tenant);
    d.storedMetricPoints = metrics.count(tenant);
    d.metricPointsLastHour = metrics.countSince(tenant, now - 60 * millisPerMinute);
    d.totalChannels = channels.count(tenant);
    d.totalUsers = users.count(tenant);

    auto active = allAlerts.filter!(a => a.isActive).array;
    active.sort!((a, b) => a.lastSeenAt > b.lastSeenAt);
    d.recentAlerts = active.length > 10 ? active[0 .. 10] : active;
    return d;
  }

  ResourceOverviewDto resourceOverview(const Principal principal, string resourceId) {
    principal.require(Scope.read);
    auto tenant = principal.tenantId;
    ResourceOverviewDto o;
    if (!resources.tryFind(tenant, resourceId, o.resource))
      throw new NotFoundException("Monitored resource", resourceId);
    o.checks = checks.findAll(tenant).filter!(c => c.resourceId == o.resource.id).array;
    o.checks.sort!((a, b) => sicmp(a.name, b.name) < 0);
    o.latestMetrics = metrics.latest(tenant, o.resource.id);
    o.latestMetrics.sort!((a, b) => a.name < b.name);
    o.activeAlerts = alerts.findAll(tenant).filter!(a => a.isActive && a.resourceId == o.resource.id).array;
    o.activeAlerts.sort!((a, b) => a.triggeredAt > b.triggeredAt);
    o.rules = rules.findAll(tenant).filter!(r => r.appliesTo(o.resource.id)).array;
    return o;
  }

  private static int healthOrder(string health) pure {
    switch (health) {
    case "critical": return 3;
    case "warning": return 2;
    case "unknown": return 1;
    default: return 0;
    }
  }
}
