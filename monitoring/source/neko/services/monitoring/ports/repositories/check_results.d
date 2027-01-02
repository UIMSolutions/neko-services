/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.ports.repositories.check_results;

import neko.monitoring.domain;

@safe:

/// Bounded history of health check results per check.
interface IHealthCheckResultRepository {
  void append(HealthCheckResult result);
  /// Newest first.
  HealthCheckResult[] recent(TenantId tenant, HealthCheckId check, size_t limit);
  /// Newest results of all checks of a tenant, newest first.
  HealthCheckResult[] recentAll(TenantId tenant, size_t limit);
  size_t count(TenantId tenant);
  size_t removeOlderThan(TenantId tenant, long cutoff);
  size_t removeForCheck(TenantId tenant, HealthCheckId check);
  TenantId[] tenants();
}
