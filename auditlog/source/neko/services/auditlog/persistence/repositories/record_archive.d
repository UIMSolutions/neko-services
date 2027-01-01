/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Raw records on top of a document storage. Everything from outside passes the mappers.
module neko.services.auditlog.persistence.repositories.record_archive;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

class RecordArchive : IRecordArchive {
  protected IDocumentStorage storage;

  this(IDocumentStorage storage) {
    this.storage = storage;
  }

  Json[] read(TenantId tenantId, string collection, long from = 0, long to = 0) {
    DocumentQuery q;
    q.from = from;
    q.to = to;
    return storage.query(tenantId.idText, collection, q).map!(d => d.content).array;
  }

  bool has(TenantId tenantId, string collection, string id) {
    StoredDocument d;
    return storage.get(tenantId.idText, collection, id, d);
  }

  Json normalize(TenantId tenantId, string collection, Json record) {
    if (record.type != Json.Type.object)
      throw new AuditValidationException("not a record");
    return checked(tenantId, collection, record).content;
  }

  size_t append(TenantId tenantId, string collection, Json[] records) {
    auto fresh = records.map!(r => checked(tenantId, collection, r))
      .filter!(d => !has(tenantId, collection, d.id)).array;
    if (fresh.length)
      storage.put(tenantId.idText, collection, fresh);
    return fresh.length;
  }

  void replaceAll(TenantId tenantId, Json[][string] collections) {
    StoredDocument[][string] documents;
    foreach (name, records; collections)
      documents[name] = records.map!(r => checked(tenantId, name, r)).array;
    storage.replace(tenantId.idText, documents);
  }

  private static StoredDocument checked(TenantId tenant, string collection, Json record) {
    switch (collection) {
    case AuditCollections.auditLogs:
      checkEnum!AuditCategory(record, "category");
      checkEnum!AuditSeverity(record, "severity");
      checkEnum!AuditOutcome(record, "outcome");
      requireText(record, "message");
      return adopt!(AuditLogEntry, AuditLogEntryMapper)(tenant, record);
    case AuditCollections.securityEvents:
      checkEnum!AuditOutcome(record, "outcome");
      requireText(record, "eventType");
      return adopt!(SecurityEvent, SecurityEventMapper)(tenant, record);
    case AuditCollections.dataAccessLogs:
      requireText(record, "dataSubject");
      return adopt!(DataAccessLog, DataAccessLogMapper)(tenant, record);
    case AuditCollections.configChangeLogs:
      requireText(record, "configType");
      return adopt!(ConfigChangeLog, ConfigChangeLogMapper)(tenant, record);
    case AuditCollections.retentionPolicies:
      checkEnum!RetentionStatus(record, "status");
      requireText(record, "name");
      if (fieldInt(record, "retentionDays") <= 0)
        throw new AuditValidationException("'retentionDays' must be positive");
      return adopt!(RetentionPolicy, RetentionPolicyMapper)(tenant, record);
    case AuditCollections.auditConfigs:
      checkEnum!AuditSeverity(record, "minimumSeverity");
      return adopt!(AuditConfig, AuditConfigMapper)(tenant, record);
    case AuditCollections.exportJobs:
      return adopt!(ExportJob, ExportJobMapper)(tenant, record);
    case AuditCollections.users:
      requireText(record, "userName");
      return adopt!(AuditUser, FieldMapper!AuditUser)(tenant, record);
    case AuditCollections.roles:
      requireText(record, "name");
      return adopt!(AuditRole, FieldMapper!AuditRole)(tenant, record);
    default:
      throw new AuditValidationException("Unknown collection: " ~ collection);
    }
  }

  private static StoredDocument adopt(TEntity, TMapper)(TenantId tenant, Json record) {
    auto entity = TMapper.fromRecord(record);
    if (entity.id.isEmpty)
      entity.id = toId!(typeof(entity.id))(generateId);
    entity.tenantId = tenant;
    if (entity.createdAt.stdTime == 0)
      entity.createdAt = currentTime();
    static if (__traits(hasMember, TEntity, "timestamp"))
      if (entity.timestamp <= 0)
        throw new AuditValidationException("'timestamp' is missing or not a time");
    return toDocument!(TEntity, TMapper)(entity);
  }

  private static void requireText(Json record, string key) {
    if (fieldString(record, key).length == 0)
      throw new AuditValidationException("'" ~ key ~ "' is missing");
  }

  /// A missing value gets its default; a wrong one is an error, not a default.
  private static void checkEnum(E)(Json record, string key) {
    auto name = fieldString(record, key);
    if (name.length && ![EnumMembers!E].any!(m => m.to!string == name))
      throw new AuditValidationException("'" ~ key ~ "' has the unknown value '" ~ name ~ "'");
  }
}
