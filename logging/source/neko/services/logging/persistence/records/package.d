/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Names of the persisted collections (one snapshot file per collection).
module neko.services.logging.persistence.records;

@safe:

enum Collections : string {
  logEntries = "log_entries",
  spans = "spans",
  logStreams = "log_streams",
  dashboards = "dashboards",
  retentionPolicies = "retention_policies",
  alertRules = "alert_rules",
  alerts = "alerts",
  channels = "notification_channels",
  pipelines = "pipelines",
  users = "users",
  refreshTokens = "refresh_tokens",
}
