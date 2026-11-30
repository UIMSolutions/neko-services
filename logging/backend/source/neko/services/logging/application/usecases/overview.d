/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.usecases.overview;

import std.algorithm : count, filter;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

class OverviewService : IOverviewUseCase {
  private ILogEntryRepository logs;
  private ISpanRepository spans;
  private ILogStreamRepository streams;
  private IDashboardRepository dashboards;
  private IAlertRuleRepository rules;
  private IAlertRepository alerts;
  private IPipelineRepository pipelines;
  private INotificationChannelRepository channels;
  private IUserRepository users;

  this(ILogEntryRepository logs, ISpanRepository spans, ILogStreamRepository streams,
      IDashboardRepository dashboards, IAlertRuleRepository rules, IAlertRepository alerts,
      IPipelineRepository pipelines, INotificationChannelRepository channels, IUserRepository users) {
    this.logs = logs;
    this.spans = spans;
    this.streams = streams;
    this.dashboards = dashboards;
    this.rules = rules;
    this.alerts = alerts;
    this.pipelines = pipelines;
    this.channels = channels;
    this.users = users;
  }

  OverviewDto summary(const Principal principal) {
    principal.require(Scope.read);
    auto tenant = principal.tenantId;
    auto now = nowMillis();

    OverviewDto o;
    o.tenantId = tenant.value;
    o.generatedAt = now;
    o.totalLogEntries = logs.count(tenant);
    o.totalSpans = spans.count(tenant);
    o.totalStreams = streams.count(tenant);
    o.totalDashboards = dashboards.count(tenant);
    o.totalAlertRules = rules.count(tenant);
    o.totalChannels = channels.count(tenant);
    o.totalUsers = users.count(tenant);

    auto allAlerts = alerts.findAll(tenant);
    o.openAlerts = allAlerts.count!(a => a.isActive);
    o.criticalAlerts = allAlerts.count!(a => a.isActive && a.severity == AlertSeverity.critical);
    auto allPipelines = pipelines.findAll(tenant);
    o.totalPipelines = allPipelines.length;
    o.activePipelines = allPipelines.count!(p => p.isActive);

    auto hourAgo = now - 60 * millisPerMinute;
    auto levels = logs.levelCounts(tenant, hourAgo);
    import std.traits : EnumMembers;

    static foreach (level; EnumMembers!LogLevel) {
      {
        auto n = levels.get(level, 0);
        o.levels ~= LevelCount(cast(string) level, n);
        o.logsLastHour += n;
        if (rank(level) >= rank(LogLevel.error))
          o.errorsLastHour += n;
      }
    }

    LogQuery recent;
    recent.minLevel = LogLevel.error;
    recent.limit = 10;
    o.recentErrors = logs.query(tenant, recent).items;
    return o;
  }
}
