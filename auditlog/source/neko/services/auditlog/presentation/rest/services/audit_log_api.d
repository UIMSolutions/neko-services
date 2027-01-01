/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.rest.services.audit_log_api;

import vibe.web.common : RestException;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.rest.interfaces;

@safe:

/// Serves IAuditLogApi. Every method works on the ports of the current caller.
class AuditLogApi : IAuditLogApi {
  private AuditLogPorts ports;

  this(AuditLogPorts ports) {
    this.ports = ports;
  }

  /// The caller's own ports, after checking that somebody is logged in.
  private AuditLogPorts mine() {
    auto caller = currentCaller;
    if (!caller.isAuthenticated)
      throw new AuthenticationRequiredException();
    return ports.forCaller(caller);
  }

  private static TenantId tenant() {
    return currentCaller.tenantId;
  }

  LoginReply login(string tenant, string userName, string password) {
    auto r = ports.authenticate.login(LoginRequest(tenant, userName, password,
        requestScope.clientAddress, requestScope.userAgent));
    return LoginReply(r.token, timeToText(r.expiresAt), infoOf(r.caller));
  }

  void logout() {
    mine();
    ports.authenticate.logout(requestScope.token);
  }

  CallerInfo me() {
    mine();
    return infoOf(currentCaller);
  }

  void changePassword(string oldPassword, string newPassword) {
    mine.authenticate.changePassword(currentCaller, oldPassword, newPassword);
  }

  Page!LogRecord listLogs(string category, string from, string to, int limit, int offset) {
    auto q = AuditLogQueryRequest(tenant);
    foreach (c; category.split(",").filter!(c => c.strip.length > 0))
      q.categories ~= parseEnum!AuditCategory(c.strip, "category");
    q.timeFrom = parseTime(from, "from");
    q.timeTo = parseTime(to, "to");
    q.limit = clampLimit(limit);
    q.offset = max(offset, 0);
    auto p = mine;
    return Page!LogRecord(p.retrieveAuditLogs.queryAuditLogs(q).map!(e => toRecord!LogRecord(e)).array,
      p.retrieveAuditLogs.countAuditLogs(tenant));
  }

  LogRecord getLog(string _id) {
    auto e = mine.retrieveAuditLogs.getAuditLog(tenant, toId!AuditLogId(_id));
    if (e.isNull)
      throw new RecordNotFoundException("Audit log entry not found");
    return toRecord!LogRecord(e);
  }

  Created writeLog(LogRecord e) {
    WriteAuditLogRequest r;
    r.tenantId = tenant;
    r.userId = e.userId.length ? toId!UserId(e.userId) : currentCaller.userId;
    r.userName = e.userName;
    r.serviceId = toId!ServiceId(e.serviceId);
    r.serviceName = e.serviceName;
    r.category = parseEnum!AuditCategory(e.category, "category");
    r.severity = parseEnum!AuditSeverity(e.severity, "severity");
    if (e.action.length)
      r.action = parseEnum!AuditAction(e.action, "action");
    r.outcome = parseEnum!AuditOutcome(e.outcome, "outcome");
    r.objectType = e.objectType;
    r.objectId = e.objectId;
    r.message = e.message;
    r.attributes = attributesOf(e.attributes);
    r.ipAddress = e.ipAddress;
    r.userAgent = e.userAgent;
    r.correlationId = e.correlationId;
    r.originApp = e.originApp;
    return Created(demand(mine.writeAuditLog.writeAuditLog(r)).id);
  }

  Page!SecurityRecord listSecurityEvents(int limit, int offset) {
    return page!SecurityRecord(mine.browseRecords.listSecurityEvents(tenant), limit, offset);
  }

  Created writeSecurityEvent(SecurityRecord e) {
    WriteSecurityEventRequest r;
    r.tenantId = tenant;
    r.userId = toId!UserId(e.userId);
    r.userName = e.userName;
    r.eventType = e.eventType;
    r.ipAddress = e.ipAddress;
    r.userAgent = e.userAgent;
    r.clientId = e.clientId;
    r.identityProvider = e.identityProvider;
    r.authMethod = e.authMethod;
    r.outcome = parseEnum!AuditOutcome(e.outcome, "outcome");
    r.failureReason = e.failureReason;
    r.riskLevel = e.riskLevel;
    r.correlationId = e.correlationId;
    return Created(demand(mine.writeSecurityEvent.writeEvent(r)).id);
  }

  Page!AccessRecord listDataAccess(int limit, int offset) {
    return page!AccessRecord(mine.browseRecords.listDataAccessLogs(tenant), limit, offset);
  }

  Created writeDataAccess(AccessRecord e) {
    WriteDataAccessLogRequest r;
    r.tenantId = tenant;
    r.accessedBy = e.accessedBy.length ? toId!UserId(e.accessedBy) : currentCaller.userId;
    r.dataSubject = e.dataSubject;
    r.dataObjectType = e.dataObjectType;
    r.dataObjectId = e.dataObjectId;
    r.accessedFields = e.accessedFields;
    r.purpose = e.purpose;
    r.channel = e.channel;
    return Created(demand(mine.writeDataAccessLog.writeLog(r)).id);
  }

  Page!ChangeRecord listConfigChanges(int limit, int offset) {
    return page!ChangeRecord(mine.browseRecords.listConfigChangeLogs(tenant), limit, offset);
  }

  Created writeConfigChange(ChangeRecord e) {
    WriteConfigChangeLogRequest r;
    r.tenantId = tenant;
    r.changedBy = e.changedBy.length ? toId!UserId(e.changedBy) : currentCaller.userId;
    r.configType = e.configType;
    r.configObjectId = e.configObjectId;
    r.changes = attributesOf(e.changes);
    r.reason = e.reason;
    return Created(demand(mine.writeConfigChange.writeChange(r)).id);
  }

  StatisticsRecord statistics() {
    return toRecord!StatisticsRecord(mine.statistics.statistics(tenant));
  }

  Page!PolicyRecord listPolicies() {
    return page!PolicyRecord(mine.manageRetention.listPolicies(tenant));
  }

  Created createPolicy(PolicyRecord p) {
    return Created(demand(mine.manageRetention.createPolicy(CreateRetentionPolicyRequest(tenant, p.name,
        p.description, p.retentionDays, categoriesOf(p.categories), p.isDefault))).id);
  }

  void updatePolicy(string _id, PolicyRecord p) {
    demand(mine.manageRetention.updatePolicy(UpdateRetentionPolicyRequest(tenant, toId!RetentionPolicyId(_id),
        p.name, p.description, p.retentionDays, categoriesOf(p.categories),
        parseEnum!RetentionStatus(p.status, "status"))));
  }

  void deletePolicy(string _id) {
    demand(mine.manageRetention.deletePolicy(tenant, toId!RetentionPolicyId(_id)));
  }

  RetentionRun enforceRetention() {
    auto r = demand(mine.enforceRetention.enforce(tenant));
    return RetentionRun(fieldInt(r.data, "retentionDays"), cast(size_t) fieldLong(r.data, "removed"));
  }

  ConfigRecord getConfig() {
    auto c = mine.manageAuditConfig.getAuditConfig(tenant);
    return c.isNull ? ConfigRecord.init : toRecord!ConfigRecord(c);
  }

  void saveConfig(ConfigRecord c) {
    auto p = mine;
    demand(saveAuditConfig(p, tenant, c));
  }

  Page!ExportRecord listExports() {
    return page!ExportRecord(mine.manageExports.listExports(tenant));
  }

  Created createExport(ExportRequest r) {
    return Created(demand(mine.manageExports.createExport(CreateExportJobRequest(tenant, currentCaller.userId,
        parseEnum!ExportFormat(r.format_, "format"), categoriesOf(r.categories), parseTime(r.from, "from"),
        parseTime(r.to, "to")))).id);
  }

  FileRecord downloadExport(string _id) {
    auto p = mine;
    auto id = toId!ExportJobId(_id);
    auto job = p.manageExports.getExport(tenant, id);
    if (job.isNull)
      throw new RecordNotFoundException("Export job not found");
    auto format = job.format_.to!string;
    return FileRecord("audit-" ~ _id ~ "." ~ format, format == "csv" ? "text/csv" : "application/json",
      p.manageExports.renderExport(tenant, id), cast(size_t) job.totalRecords);
  }

  void deleteExport(string _id) {
    demand(mine.manageExports.deleteExport(tenant, toId!ExportJobId(_id)));
  }

  FileRecord exportData(string _collection, string format, string from, string to) {
    auto f = mine.transfer.exportData(currentCaller, _collection, format, parseTime(from, "from"), parseTime(to, "to"));
    return FileRecord(f.fileName, f.mimeType, f.content, f.records);
  }

  ImportReport importData(string _collection, string format, string content, bool dryRun) {
    return mine.transfer.importData(currentCaller, _collection, format, content, dryRun);
  }

  Json createBackup() {
    return mine.backup.createBackup(currentCaller);
  }

  RestoreReport restoreBackup(Json backup, bool acceptOtherTenant) {
    return mine.backup.restoreBackup(currentCaller, backup, acceptOtherTenant);
  }

  Page!UserRecord listUsers() {
    return page!UserRecord(mine.manageUsers.listUsers(currentCaller));
  }

  Created createUser(UserRecord u) {
    return Created(mine.manageUsers.createUser(currentCaller, saveRequest(u)).id);
  }

  void updateUser(string _id, UserRecord u) {
    mine.manageUsers.updateUser(currentCaller, _id, saveRequest(u));
  }

  void deleteUser(string _id) {
    mine.manageUsers.deleteUser(currentCaller, _id);
  }

  Page!RoleRecord listRoles() {
    return page!RoleRecord(mine.manageUsers.listRoles(currentCaller));
  }

  Created createRole(RoleRecord r) {
    return Created(mine.manageUsers.createRole(currentCaller, RoleInfo(r.name, r.description, r.permissions)).name);
  }

  void deleteRole(string _name) {
    mine.manageUsers.deleteRole(currentCaller, _name);
  }

  Page!TenantInfo listTenants() {
    auto all = mine.manageTenants.listTenants(currentCaller);
    return Page!TenantInfo(all, all.length);
  }

  Created createTenant(string id, string name, string adminUser, string adminPassword) {
    return Created(mine.manageTenants.createTenant(currentCaller,
      CreateTenantRequest(id, name, adminUser, adminPassword)).id);
  }

  void setTenantActive(string _id, bool active) {
    mine.manageTenants.setTenantActive(currentCaller, _id, active);
  }

  Json health() {
    auto r = ports.health.check();
    if (!r.isReady)
      throw new RestException(503, "The service is not ready");
    return healthJson(r);
  }

  private static SaveUserRequest saveRequest(UserRecord u) {
    return SaveUserRequest(u.userName, u.displayName, u.email, u.password, u.roles, u.language, u.active);
  }

  private static CallerInfo infoOf(const Caller c) {
    return CallerInfo(c.tenantId.idText, c.userId.idText, c.userName, c.displayName,
      c.permissions.map!(p => cast(string) p).array);
  }
}

/// Creates or updates the one configuration of a tenant.
UsecaseResult saveAuditConfig(AuditLogPorts p, TenantId tenant, ConfigRecord c) {
  auto severity = parseEnum!AuditSeverity(c.minimumSeverity, "minimumSeverity");
  auto status = parseEnum!ConfigStatus(c.status, "status");
  auto current = p.manageAuditConfig.getAuditConfig(tenant);
  string id = current.id.idText;
  if (current.isNull)
    id = demand(p.manageAuditConfig.createAuditConfig(CreateAuditConfigRequest(tenant, c.name, c.logDataAccess,
        c.logDataModification, c.logSecurityEvents, c.logConfigurationChanges, c.enableDataMasking, c.maskedFields,
        c.excludedServices, severity, c.rateLimitPerSecond))).id;
  return p.manageAuditConfig.updateAuditConfig(UpdateAuditConfigRequest(toId!AuditConfigId(id), tenant, c.name, status,
      c.logDataAccess, c.logDataModification, c.logSecurityEvents, c.logConfigurationChanges, c.enableDataMasking,
      c.maskedFields, c.excludedServices, severity, c.rateLimitPerSecond));
}

AuditCategory[] categoriesOf(const string[] names) {
  return names.map!(n => parseEnum!AuditCategory(n, "category")).array;
}

private AuditAttribute[] attributesOf(AttributeRecord[] attributes) {
  return attributes.map!(a => AuditAttribute(a.name, a.oldValue, a.newValue)).array;
}

private int clampLimit(int limit) {
  return min(max(limit, 1), 1000);
}

private Page!To page(To, From)(From[] all) {
  return Page!To(all.map!(e => toRecord!To(e)).array, all.length);
}

private Page!To page(To, From)(From[] all, int limit, int offset) {
  auto start = min(cast(size_t) max(offset, 0), all.length);
  auto end = min(start + clampLimit(limit), all.length);
  return Page!To(all[start .. end].map!(e => toRecord!To(e)).array, all.length);
}
