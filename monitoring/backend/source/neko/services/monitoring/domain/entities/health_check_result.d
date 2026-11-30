/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.domain.entities.health_check_result;

import neko.monitoring.domain.entities.base;
import neko.monitoring.domain.enumerations;
import neko.monitoring.domain.types;

@safe:

/// Outcome of one execution of a health check.
struct HealthCheckResult {
  mixin TenantScoped!HealthCheckResultId;

  HealthCheckId checkId;
  MonitoredResourceId resourceId;
  CheckStatus status = CheckStatus.unknown;
  double value = 0;
  string message;
  int responseTimeMs;
  int httpStatusCode;
  long executedAt;
  ResultOrigin origin = ResultOrigin.agent;
}
