/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.rest.interfaces.audit_log_api;

import vibe.web.common : method, path, viaBody, viaQuery;
import vibe.http.common : HTTPMethod;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.rest.interfaces.models;

@safe:

/// The REST API, version 1. The server implements it, AuditLogClient calls it.
/// The tenant is never a parameter: it follows from the login.
@path("/api/v1/")
interface IAuditLogApi {
@safe:
  @method(HTTPMethod.POST) @path("auth/login")
  LoginReply login(string tenant, string userName, string password);
  @method(HTTPMethod.POST) @path("auth/logout")
  void logout();
  @method(HTTPMethod.GET) @path("auth/me")
  CallerInfo me();
  @method(HTTPMethod.POST) @path("auth/password")
  void changePassword(string oldPassword, string newPassword);

  @method(HTTPMethod.GET) @path("auditlog")
  Page!LogRecord listLogs(string category = "", string from = "", string to = "", int limit = 100, int offset = 0);
  @method(HTTPMethod.GET) @path("auditlog/:id")
  LogRecord getLog(string _id);
  @method(HTTPMethod.POST) @path("auditlog")
  Created writeLog(@viaBody() LogRecord entry);
  @method(HTTPMethod.GET) @path("security-events")
  Page!SecurityRecord listSecurityEvents(int limit = 100, int offset = 0);
  @method(HTTPMethod.POST) @path("security-events")
  Created writeSecurityEvent(@viaBody() SecurityRecord entry);
  @method(HTTPMethod.GET) @path("data-access")
  Page!AccessRecord listDataAccess(int limit = 100, int offset = 0);
  @method(HTTPMethod.POST) @path("data-access")
  Created writeDataAccess(@viaBody() AccessRecord entry);
  @method(HTTPMethod.GET) @path("config-changes")
  Page!ChangeRecord listConfigChanges(int limit = 100, int offset = 0);
  @method(HTTPMethod.POST) @path("config-changes")
  Created writeConfigChange(@viaBody() ChangeRecord entry);
  @method(HTTPMethod.GET) @path("statistics")
  StatisticsRecord statistics();

  @method(HTTPMethod.GET) @path("retention")
  Page!PolicyRecord listPolicies();
  @method(HTTPMethod.POST) @path("retention")
  Created createPolicy(@viaBody() PolicyRecord policy);
  @method(HTTPMethod.PUT) @path("retention/:id")
  void updatePolicy(string _id, @viaBody() PolicyRecord policy);
  @method(HTTPMethod.DELETE) @path("retention/:id")
  void deletePolicy(string _id);
  @method(HTTPMethod.POST) @path("retention-runs")
  RetentionRun enforceRetention();
  @method(HTTPMethod.GET) @path("configs")
  ConfigRecord getConfig();
  @method(HTTPMethod.PUT) @path("configs")
  void saveConfig(@viaBody() ConfigRecord config);

  @method(HTTPMethod.GET) @path("exports")
  Page!ExportRecord listExports();
  @method(HTTPMethod.POST) @path("exports")
  Created createExport(@viaBody() ExportRequest request);
  @method(HTTPMethod.GET) @path("exports/:id/download")
  FileRecord downloadExport(string _id);
  @method(HTTPMethod.DELETE) @path("exports/:id")
  void deleteExport(string _id);

  /// `collection` is audit_logs, security_events, data_access_logs, config_change_logs or retention_policies.
  @method(HTTPMethod.GET) @path("data/:collection")
  FileRecord exportData(string _collection, string format = "json", string from = "", string to = "");
  @method(HTTPMethod.POST) @path("data/:collection")
  ImportReport importData(string _collection, string format, string content, bool dryRun = false);
  @method(HTTPMethod.GET) @path("backup")
  Json createBackup();
  @method(HTTPMethod.POST) @path("restore")
  RestoreReport restoreBackup(Json backup, bool acceptOtherTenant = false);

  @method(HTTPMethod.GET) @path("users")
  Page!UserRecord listUsers();
  @method(HTTPMethod.POST) @path("users")
  Created createUser(@viaBody() UserRecord user);
  @method(HTTPMethod.PUT) @path("users/:id")
  void updateUser(string _id, @viaBody() UserRecord user);
  @method(HTTPMethod.DELETE) @path("users/:id")
  void deleteUser(string _id);
  @method(HTTPMethod.GET) @path("roles")
  Page!RoleRecord listRoles();
  @method(HTTPMethod.POST) @path("roles")
  Created createRole(@viaBody() RoleRecord role);
  @method(HTTPMethod.DELETE) @path("roles/:name")
  void deleteRole(string _name);
  @method(HTTPMethod.GET) @path("tenants")
  Page!TenantInfo listTenants();
  @method(HTTPMethod.POST) @path("tenants")
  Created createTenant(string id, string name, string adminUser, string adminPassword);
  @method(HTTPMethod.PUT) @path("tenants/:id/active")
  void setTenantActive(string _id, bool active);

  /// Answers 503 if the service is not ready.
  @method(HTTPMethod.GET) @path("health")
  Json health();
}
