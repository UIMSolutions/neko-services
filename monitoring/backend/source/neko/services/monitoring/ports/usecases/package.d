/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports: the operations the presentation adapters may invoke.
module neko.monitoring.ports.usecases;

import neko.monitoring.domain;
import neko.monitoring.application.dtos;

@safe:

interface IAuthenticationUseCase {
  TokenResponse login(LoginRequest request);
  TokenResponse refresh(RefreshRequest request);
  /// Revoke the refresh token (and optionally all sessions of the user).
  void logout(const Principal principal, string refreshToken, bool everywhere);
  /// Validate a bearer token and build the principal (throws AuthenticationException).
  Principal authenticate(string bearerToken);
  void changePassword(const Principal principal, ChangePasswordRequest request);
  UserDto currentUser(const Principal principal);
}

interface IUserManagementUseCase {
  UserDto[] list(const Principal principal);
  UserDto get(const Principal principal, string id);
  UserDto create(const Principal principal, CreateUserRequest request);
  UserDto update(const Principal principal, string id, UpdateUserRequest request);
  void remove(const Principal principal, string id);
}

/// CRUD for configuration aggregates (resources, definitions, checks, rules, channels).
interface IResourceUseCase(T) {
  T[] list(const Principal principal);
  T get(const Principal principal, string id);
  T create(const Principal principal, T draft);
  T update(const Principal principal, string id, T replacement);
  void remove(const Principal principal, string id);
}

interface IMetricUseCase {
  Metric push(const Principal principal, PushMetricRequest request);
  BatchResult pushBatch(const Principal principal, PushMetricRequest[] requests);
  Page!Metric query(const Principal principal, MetricQuery query);
  Metric get(const Principal principal, string id);
  MetricSummary summary(const Principal principal, string resourceId, string name, long fromTime, long toTime);
  Metric[] latest(const Principal principal, string resourceId);
}

interface IHealthCheckUseCase {
  /// An agent reports the result of a push-only (or any) check.
  HealthCheckResult record(const Principal principal, string checkId, RecordResultRequest request);
  HealthCheckResult[] results(const Principal principal, string checkId, size_t limit);
  HealthCheckResult[] recentResults(const Principal principal, size_t limit);
  /// Probe an availability / customHttp check now.
  HealthCheckResult runNow(const Principal principal, string checkId);
  /// Probe every due check of every tenant (scheduler); returns the number executed.
  size_t runDue();
}

interface IAlertUseCase {
  Alert[] list(const Principal principal, AlertFilter filter);
  Alert get(const Principal principal, string id);
  Alert acknowledge(const Principal principal, string id);
  Alert resolve(const Principal principal, string id);
  void remove(const Principal principal, string id);
  /// Evaluate all rules of the caller's tenant now; returns the number of alerts raised or updated.
  size_t evaluateNow(const Principal principal);

  // ── system operations (no principal: called by other use cases / workers) ──
  /// Evaluate the rules that watch `name` of `resource` (after a metric push).
  size_t evaluateMetric(TenantId tenant, MonitoredResourceId resource, string name);
  /// Evaluate every enabled rule of every tenant (scheduler).
  size_t evaluateAll();
  /// A health check changed to warning / critical.
  void raiseForCheck(const ref HealthCheck check, const ref HealthCheckResult result);
  /// A health check recovered.
  void resolveForCheck(const ref HealthCheck check);
}

interface IDashboardUseCase {
  DashboardDto summary(const Principal principal);
  ResourceOverviewDto resourceOverview(const Principal principal, string resourceId);
}

interface IRetentionUseCase {
  RetentionReport enforce(TenantId tenant);
  RetentionReport[] enforceAll();
}
