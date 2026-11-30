/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.monitoring.application.dtos.dashboard;

import neko.monitoring.domain;

@safe:

struct ResourceHealthDto {
  string id;
  string name;
  string resourceType;
  string state;
  string health;
  size_t checks;
  size_t failingChecks;
  size_t activeAlerts;
  long lastSeenAt;
}

struct DashboardDto {
  string tenantId;
  size_t totalResources;
  size_t healthyResources;
  size_t warningResources;
  size_t criticalResources;
  size_t unknownResources;
  size_t totalChecks;
  size_t enabledChecks;
  size_t failingChecks;
  size_t openAlerts;
  size_t acknowledgedAlerts;
  size_t criticalAlerts;
  size_t totalAlertRules;
  size_t enabledAlertRules;
  size_t totalMetricDefinitions;
  size_t storedMetricPoints;
  size_t metricPointsLastHour;
  size_t totalChannels;
  size_t totalUsers;
  ResourceHealthDto[] resources;
  Alert[] recentAlerts;
  long generatedAt;
}

/// Everything the resource object page shows.
struct ResourceOverviewDto {
  MonitoredResource resource;
  HealthCheck[] checks;
  Metric[] latestMetrics;
  Alert[] activeAlerts;
  AlertRule[] rules;
}

struct RetentionReport {
  string tenantId;
  size_t metricsRemoved;
  size_t checkResultsRemoved;
  size_t alertsRemoved;
  size_t tokensRemoved;
  long executedAt;
}
