/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.ports.repositories.repository;

import neko.services.logging.domain;

@safe:

/// Generic tenant-isolated repository (driven port).
interface ITenantRepository(T) {
  bool tryFind(TenantId tenant, string id, out T value);
  T[] findAll(TenantId tenant);
  size_t count(TenantId tenant);
  /// Insert or replace (by tenant + id).
  void save(T value);
  bool remove(TenantId tenant, string id);
  /// Remove all values of `tenant` that satisfy `predicate`; returns the number removed.
  size_t removeWhere(TenantId tenant, scope bool delegate(const ref T) @safe predicate);
  /// All tenants that own at least one value.
  TenantId[] tenants();
}

alias ILogStreamRepository = ITenantRepository!LogStream;
alias IDashboardRepository = ITenantRepository!Dashboard;
alias IRetentionPolicyRepository = ITenantRepository!RetentionPolicy;
alias IAlertRuleRepository = ITenantRepository!AlertRule;
alias IAlertRepository = ITenantRepository!Alert;
alias INotificationChannelRepository = ITenantRepository!NotificationChannel;
alias IPipelineRepository = ITenantRepository!Pipeline;
