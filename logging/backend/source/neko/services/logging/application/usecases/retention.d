/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.usecases.retention;

import std.algorithm : canFind;
import neko.services.logging.domain;
import neko.services.logging.application.dtos;
import neko.services.logging.ports;

@safe:

/// Purges expired logs, spans, resolved alerts and refresh tokens.
class RetentionService : IRetentionUseCase {
  private ILogEntryRepository logs;
  private ISpanRepository spans;
  private IAlertRepository alerts;
  private IRetentionPolicyRepository policies;
  private IRefreshTokenRepository refreshTokens;
  private int defaultDays;

  this(ILogEntryRepository logs, ISpanRepository spans, IAlertRepository alerts,
      IRetentionPolicyRepository policies, IRefreshTokenRepository refreshTokens, int defaultDays) {
    this.logs = logs;
    this.spans = spans;
    this.alerts = alerts;
    this.policies = policies;
    this.refreshTokens = refreshTokens;
    this.defaultDays = defaultDays;
  }

  RetentionReport enforce(TenantId tenant) {
    auto now = nowMillis();
    auto tenantPolicies = policies.findAll(tenant);

    RetentionReport report;
    report.tenantId = tenant.value;
    report.executedAt = now;
    report.logRetentionDays = RetentionEvaluator.effectiveDays(tenantPolicies, DataType.logs, defaultDays);
    report.traceRetentionDays = RetentionEvaluator.effectiveDays(tenantPolicies, DataType.traces, defaultDays);

    auto logCutoff = RetentionEvaluator.cutoff(report.logRetentionDays, now);
    auto traceCutoff = RetentionEvaluator.cutoff(report.traceRetentionDays, now);

    report.logsRemoved = logs.removeOlderThan(tenant, logCutoff);
    report.spansRemoved = spans.removeWhere(tenant, (const ref Span s) => s.startTime < traceCutoff);
    report.alertsRemoved = alerts.removeWhere(tenant,
        (const ref Alert a) => a.state == AlertState.resolved && a.resolvedAt < logCutoff);
    report.tokensRemoved = refreshTokens.removeWhere(tenant,
        (const ref RefreshToken t) => t.expiresAt < now);
    return report;
  }

  RetentionReport[] enforceAll() {
    TenantId[] all;
    foreach (list; [logs.tenants, spans.tenants, alerts.tenants, refreshTokens.tenants])
      foreach (t; list)
        if (!all.canFind(t))
          all ~= t;

    RetentionReport[] reports;
    foreach (t; all)
      reports ~= enforce(t);
    return reports;
  }
}
