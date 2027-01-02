/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Names of the persisted collections (one snapshot file per collection).
module neko.monitoring.persistence.records;

@safe:

enum Collections : string {
  resources = "monitored_resources",
  metricDefinitions = "metric_definitions",
  metrics = "metrics",
  healthChecks = "health_checks",
  checkResults = "health_check_results",
  alertRules = "alert_rules",
  alerts = "alerts",
  channels = "notification_channels",
  users = "users",
  refreshTokens = "refresh_tokens",
}
