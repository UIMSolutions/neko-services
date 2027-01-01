/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Names of the record collections. They are the same in every storage.
module neko.services.auditlog.domain.types.collections;

import neko.service;
import neko.services.auditlog.domain;

@safe:

enum AuditCollections : string {
  auditLogs = "audit_logs",
  securityEvents = "security_events",
  dataAccessLogs = "data_access_logs",
  configChangeLogs = "config_change_logs",
  retentionPolicies = "retention_policies",
  auditConfigs = "audit_configs",
  exportJobs = "export_jobs",
  users = "users",
  roles = "roles",
  sessions = "sessions",
  tenants = "tenants",
}

/// Collections a backup holds. Sessions are left out: a restore must not revive logins.
/// The tenant registry is left out: it belongs to the platform, not to a tenant.
immutable string[] backupCollections = [
  AuditCollections.auditLogs, AuditCollections.securityEvents, AuditCollections.dataAccessLogs,
  AuditCollections.configChangeLogs, AuditCollections.retentionPolicies, AuditCollections.auditConfigs,
  AuditCollections.exportJobs, AuditCollections.users, AuditCollections.roles,
];

/// Collections that can be exported and imported as JSON, YAML or CSV.
immutable string[] transferCollections = [
  AuditCollections.auditLogs, AuditCollections.securityEvents, AuditCollections.dataAccessLogs,
  AuditCollections.configChangeLogs, AuditCollections.retentionPolicies,
];

/// Version of the record layout. Increment on breaking changes.
enum int auditRecordSchemaVersion = 1;
