/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.application.dtos.overview;

import neko.services.logging.domain;

@safe:

struct LevelCount {
  string level;
  size_t count;
}

struct OverviewDto {
  string tenantId;
  size_t totalLogEntries;
  size_t logsLastHour;
  size_t errorsLastHour;
  size_t totalSpans;
  size_t totalStreams;
  size_t totalDashboards;
  size_t totalAlertRules;
  size_t openAlerts;
  size_t criticalAlerts;
  size_t totalPipelines;
  size_t activePipelines;
  size_t totalChannels;
  size_t totalUsers;
  LevelCount[] levels;
  LogEntry[] recentErrors;
  long generatedAt;
}

struct RetentionReport {
  string tenantId;
  int logRetentionDays;
  int traceRetentionDays;
  size_t logsRemoved;
  size_t spansRemoved;
  size_t alertsRemoved;
  size_t tokensRemoved;
  long executedAt;
}
