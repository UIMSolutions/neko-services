/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports: the operations the presentation adapters may invoke.
module neko.services.logging.ports.usecases;

import neko.services.logging.domain;
import neko.services.logging.application.dtos;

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

interface ILogIngestionUseCase {
  LogEntry ingest(const Principal principal, IngestLogRequest request);
  BatchResult ingestBatch(const Principal principal, IngestLogRequest[] requests);
}

interface ILogSearchUseCase {
  Page!LogEntry search(const Principal principal, LogQuery query);
  LogEntry get(const Principal principal, string id);
}

interface ITraceUseCase {
  Span ingest(const Principal principal, IngestSpanRequest request);
  BatchResult ingestBatch(const Principal principal, IngestSpanRequest[] requests);
  Span[] trace(const Principal principal, string traceId);
  TraceSummary[] recentTraces(const Principal principal, size_t limit);
}

/// CRUD for configuration aggregates (streams, dashboards, rules, …).
interface IResourceUseCase(T) {
  T[] list(const Principal principal);
  T get(const Principal principal, string id);
  T create(const Principal principal, T draft);
  T update(const Principal principal, string id, T replacement);
  void remove(const Principal principal, string id);
}

interface IAlertUseCase {
  Alert[] list(const Principal principal, string state);
  Alert get(const Principal principal, string id);
  Alert acknowledge(const Principal principal, string id);
  Alert resolve(const Principal principal, string id);
  void remove(const Principal principal, string id);
  /// Evaluate all enabled rules against a freshly ingested entry.
  void evaluate(const ref LogEntry entry);
}

interface IOverviewUseCase {
  OverviewDto summary(const Principal principal);
}

interface IRetentionUseCase {
  RetentionReport enforce(TenantId tenant);
  RetentionReport[] enforceAll();
}
