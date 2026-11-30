/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Purges expired metric points, check results, resolved alerts and refresh tokens.
module neko.monitoring.application.usecases.retention;

import neko.monitoring.domain;
import neko.monitoring.application.dtos;
import neko.monitoring.ports;

@safe:

struct RetentionSettings {
  int metricDays = 7;
  int checkResultDays = 7;
  int alertDays = 30;
}

class RetentionService : IRetentionUseCase {
  private IMetricRepository metrics;
  private IHealthCheckResultRepository results;
  private IAlertRepository alerts;
  private IRefreshTokenRepository refreshTokens;
  private RetentionSettings settings;

  this(IMetricRepository metrics, IHealthCheckResultRepository results, IAlertRepository alerts,
      IRefreshTokenRepository refreshTokens, RetentionSettings settings) {
    this.metrics = metrics;
    this.results = results;
    this.alerts = alerts;
    this.refreshTokens = refreshTokens;
    this.settings = settings;
  }

  RetentionReport enforce(TenantId tenant) {
    auto now = nowMillis();
    RetentionReport r;
    r.tenantId = tenant.value;
    r.executedAt = now;
    r.metricsRemoved = metrics.removeOlderThan(tenant, now - settings.metricDays * millisPerDay);
    r.checkResultsRemoved = results.removeOlderThan(tenant, now - settings.checkResultDays * millisPerDay);
    auto alertCutoff = now - settings.alertDays * millisPerDay;
    r.alertsRemoved = alerts.removeWhere(tenant, (const ref Alert a) => !a.isActive && a.resolvedAt < alertCutoff);
    r.tokensRemoved = refreshTokens.removeWhere(tenant, (const ref RefreshToken t) => !t.isUsable(now));
    return r;
  }

  RetentionReport[] enforceAll() {
    bool[string] seen;
    TenantId[] tenants;
    foreach (list; [metrics.tenants(), results.tenants(), alerts.tenants(), refreshTokens.tenants()])
      foreach (t; list)
        if (t.value !in seen) {
          seen[t.value] = true;
          tenants ~= t;
        }
    RetentionReport[] reports;
    foreach (t; tenants)
      reports ~= enforce(t);
    return reports;
  }
}
