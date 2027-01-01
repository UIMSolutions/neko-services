/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Wraps the ports that take a bare tenant id. Each call checks the caller's
/// permission and that the tenant is the caller's own.
module neko.services.auditlog.application.services.access_guard;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

AuditLogPorts guardPorts(AuditLogPorts raw, const Caller caller) {
  auto g = raw;
  g.writeAuditLog = new GuardedWriteAuditLog(raw.writeAuditLog, caller);
  g.retrieveAuditLogs = new GuardedRetrieveAuditLogs(raw.retrieveAuditLogs, caller);
  g.browseRecords = new GuardedBrowseRecords(raw.browseRecords, caller);
  g.writeSecurityEvent = new GuardedWriteSecurityEvent(raw.writeSecurityEvent, caller);
  g.writeDataAccessLog = new GuardedWriteDataAccessLog(raw.writeDataAccessLog, caller);
  g.writeConfigChange = new GuardedWriteConfigChange(raw.writeConfigChange, caller);
  g.manageRetention = new GuardedRetention(raw.manageRetention, caller);
  g.enforceRetention = new GuardedEnforceRetention(raw.enforceRetention, caller);
  g.manageAuditConfig = new GuardedAuditConfig(raw.manageAuditConfig, caller);
  g.manageExports = new GuardedExports(raw.manageExports, caller);
  g.statistics = new GuardedStatistics(raw.statistics, caller);
  return g;
}

private abstract class Guarded(Port) {
  protected Port inner;
  protected const Caller caller;

  this(Port inner, const Caller caller) {
    this.inner = inner;
    this.caller = caller;
  }
}

private class GuardedWriteAuditLog : Guarded!IWriteAuditLogUseCase, IWriteAuditLogUseCase {
  this(IWriteAuditLogUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult writeAuditLog(WriteAuditLogRequest req) {
    caller.require(Permission.logsWrite, req.tenantId);
    return inner.writeAuditLog(req);
  }
}

private class GuardedWriteSecurityEvent : Guarded!IWriteSecurityEventUseCase, IWriteSecurityEventUseCase {
  this(IWriteSecurityEventUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult writeEvent(WriteSecurityEventRequest req) {
    caller.require(Permission.logsWrite, req.tenantId);
    return inner.writeEvent(req);
  }
}

private class GuardedWriteDataAccessLog : Guarded!IWriteDataAccessLogUseCase, IWriteDataAccessLogUseCase {
  this(IWriteDataAccessLogUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult writeLog(WriteDataAccessLogRequest req) {
    caller.require(Permission.logsWrite, req.tenantId);
    return inner.writeLog(req);
  }
}

private class GuardedWriteConfigChange : Guarded!IWriteConfigChangeUseCase, IWriteConfigChangeUseCase {
  this(IWriteConfigChangeUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult writeChange(WriteConfigChangeLogRequest req) {
    caller.require(Permission.logsWrite, req.tenantId);
    return inner.writeChange(req);
  }
}

private class GuardedRetrieveAuditLogs : Guarded!IRetrieveAuditLogsUseCase, IRetrieveAuditLogsUseCase {
  this(IRetrieveAuditLogsUseCase inner, const Caller caller) { super(inner, caller); }

  AuditLogEntry[] queryAuditLogs(AuditLogQueryRequest req) {
    caller.require(Permission.logsRead, req.tenantId);
    return inner.queryAuditLogs(req);
  }

  bool hasAuditLog(TenantId tenantId, AuditLogId id) {
    caller.require(Permission.logsRead, tenantId);
    return inner.hasAuditLog(tenantId, id);
  }

  AuditLogEntry getAuditLog(TenantId tenantId, AuditLogId id) {
    caller.require(Permission.logsRead, tenantId);
    return inner.getAuditLog(tenantId, id);
  }

  AuditLogEntry[] listAuditLogs(TenantId tenantId, AuditCategory category) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listAuditLogs(tenantId, category);
  }

  AuditLogEntry[] listAuditLogs(TenantId tenantId, UserId userId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listAuditLogs(tenantId, userId);
  }

  AuditLogEntry[] listAuditLogs(TenantId tenantId, string correlationId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listAuditLogs(tenantId, correlationId);
  }

  size_t countAuditLogs(TenantId tenantId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.countAuditLogs(tenantId);
  }
}

private class GuardedBrowseRecords : Guarded!IBrowseAuditRecordsUseCase, IBrowseAuditRecordsUseCase {
  this(IBrowseAuditRecordsUseCase inner, const Caller caller) { super(inner, caller); }

  SecurityEvent[] listSecurityEvents(TenantId tenantId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listSecurityEvents(tenantId);
  }

  SecurityEvent getSecurityEvent(TenantId tenantId, SecurityEventId id) {
    caller.require(Permission.logsRead, tenantId);
    return inner.getSecurityEvent(tenantId, id);
  }

  DataAccessLog[] listDataAccessLogs(TenantId tenantId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listDataAccessLogs(tenantId);
  }

  DataAccessLog getDataAccessLog(TenantId tenantId, DataAccessLogId id) {
    caller.require(Permission.logsRead, tenantId);
    return inner.getDataAccessLog(tenantId, id);
  }

  ConfigChangeLog[] listConfigChangeLogs(TenantId tenantId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.listConfigChangeLogs(tenantId);
  }

  ConfigChangeLog getConfigChangeLog(TenantId tenantId, ConfigChangeLogId id) {
    caller.require(Permission.logsRead, tenantId);
    return inner.getConfigChangeLog(tenantId, id);
  }
}

private class GuardedRetention : Guarded!IManageRetentionUseCase, IManageRetentionUseCase {
  this(IManageRetentionUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult createPolicy(CreateRetentionPolicyRequest req) {
    caller.require(Permission.settingsManage, req.tenantId);
    return inner.createPolicy(req);
  }

  bool existsPolicy(TenantId tenantId, RetentionPolicyId policyId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.existsPolicy(tenantId, policyId);
  }

  RetentionPolicy getPolicy(TenantId tenantId, RetentionPolicyId policyId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.getPolicy(tenantId, policyId);
  }

  RetentionPolicy[] listPolicies(TenantId tenantId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.listPolicies(tenantId);
  }

  UsecaseResult updatePolicy(UpdateRetentionPolicyRequest req) {
    caller.require(Permission.settingsManage, req.tenantId);
    return inner.updatePolicy(req);
  }

  UsecaseResult deletePolicy(TenantId tenantId, RetentionPolicyId policyId) {
    caller.require(Permission.settingsManage, tenantId);
    return inner.deletePolicy(tenantId, policyId);
  }
}

private class GuardedEnforceRetention : Guarded!IEnforceRetentionUseCase, IEnforceRetentionUseCase {
  this(IEnforceRetentionUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult enforce(TenantId tenantId) {
    caller.require(Permission.settingsManage, tenantId);
    return inner.enforce(tenantId);
  }
}

private class GuardedAuditConfig : Guarded!IManageAuditConfigUseCase, IManageAuditConfigUseCase {
  this(IManageAuditConfigUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult createAuditConfig(CreateAuditConfigRequest req) {
    caller.require(Permission.settingsManage, req.tenantId);
    return inner.createAuditConfig(req);
  }

  bool existsAuditConfig(TenantId tenantId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.existsAuditConfig(tenantId);
  }

  AuditConfig getAuditConfig(TenantId tenantId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.getAuditConfig(tenantId);
  }

  AuditConfig[] listAuditConfigs(TenantId tenantId) {
    caller.require(Permission.settingsRead, tenantId);
    return inner.listAuditConfigs(tenantId);
  }

  UsecaseResult updateAuditConfig(UpdateAuditConfigRequest req) {
    caller.require(Permission.settingsManage, req.tenantId);
    return inner.updateAuditConfig(req);
  }

  UsecaseResult deleteAuditConfig(TenantId tenantId, AuditConfigId id) {
    caller.require(Permission.settingsManage, tenantId);
    return inner.deleteAuditConfig(tenantId, id);
  }
}

private class GuardedExports : Guarded!IManageExportsUseCase, IManageExportsUseCase {
  this(IManageExportsUseCase inner, const Caller caller) { super(inner, caller); }

  UsecaseResult createExport(CreateExportJobRequest req) {
    caller.require(Permission.dataExport, req.tenantId);
    return inner.createExport(req);
  }

  bool hasExport(TenantId tenantId, ExportJobId id) {
    caller.require(Permission.dataExport, tenantId);
    return inner.hasExport(tenantId, id);
  }

  ExportJob getExport(TenantId tenantId, ExportJobId id) {
    caller.require(Permission.dataExport, tenantId);
    return inner.getExport(tenantId, id);
  }

  ExportJob[] listExports(TenantId tenantId) {
    caller.require(Permission.dataExport, tenantId);
    return inner.listExports(tenantId);
  }

  UsecaseResult deleteExport(TenantId tenantId, ExportJobId id) {
    caller.require(Permission.dataExport, tenantId);
    return inner.deleteExport(tenantId, id);
  }

  string renderExport(TenantId tenantId, ExportJobId id) {
    caller.require(Permission.dataExport, tenantId);
    return inner.renderExport(tenantId, id);
  }
}

private class GuardedStatistics : Guarded!IAuditStatisticsService, IAuditStatisticsService {
  this(IAuditStatisticsService inner, const Caller caller) { super(inner, caller); }

  AuditStatistics statistics(TenantId tenantId) {
    caller.require(Permission.logsRead, tenantId);
    return inner.statistics(tenantId);
  }
}
