/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.operations.backup;

import std.datetime.timezone : UTC;
import std.digest : toHexString, LetterCase;
import std.digest.sha : SHA256;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

/// Backup document: {format, version, tenant, createdAt, checksum, collections: {name: [records]}}
class BackupUseCase : IBackupUseCase {
  enum string backupFormat = "neko-auditlog-backup";

  protected IRecordArchive archive;
  protected IWriteConfigChangeUseCase changeLog;

  this(IRecordArchive archive, IWriteConfigChangeUseCase changeLog) {
    this.archive = archive;
    this.changeLog = changeLog;
  }

  Json createBackup(const Caller caller) {
    caller.require(Permission.backupCreate);
    auto collections = Json.emptyObject;
    foreach (name; backupCollections)
      collections[name] = Json(archive.read(caller.tenantId, name));

    auto backup = Json.emptyObject;
    backup["format"] = backupFormat;
    backup["version"] = auditRecordSchemaVersion;
    backup["tenant"] = caller.tenantId.idText;
    backup["createdAt"] = Clock.currTime(UTC()).toISOExtString;
    backup["checksum"] = checksum(collections);
    backup["collections"] = collections;
    return backup;
  }

  RestoreReport restoreBackup(const Caller caller, Json backup, bool acceptOtherTenant) {
    caller.require(Permission.backupRestore);
    if (backup.type != Json.Type.object || fieldString(backup, "format") != backupFormat)
      throw new AuditValidationException("This is not an audit log backup");
    if (fieldInt(backup, "version") != auditRecordSchemaVersion)
      throw new AuditValidationException("This backup version is not supported");
    auto collections = backup["collections"];
    if (collections.type != Json.Type.object || checksum(collections) != fieldString(backup, "checksum"))
      throw new AuditValidationException("The backup is damaged: the checksum does not match");

    RestoreReport report;
    report.sourceTenant = fieldString(backup, "tenant");
    report.createdAt = fieldString(backup, "createdAt");
    if (report.sourceTenant != caller.tenantId.idText && !acceptOtherTenant)
      throw new AuditValidationException("This backup belongs to another tenant: " ~ report.sourceTenant);

    // Check everything before the first change
    Json[][string] records;
    foreach (name; backupCollections) {
      auto list = name in collections;
      if (list is null || list.type != Json.Type.array)
        throw new AuditValidationException("The backup lacks the collection " ~ name);
      Json[] normalized;
      foreach (record; list.get!(Json[]))
        normalized ~= archive.normalize(caller.tenantId, name, record);
      records[name] = normalized;
    }
    ensureLoginsAllowed(caller, records);

    archive.replaceAll(caller.tenantId, records);
    foreach (name, list; records)
      report.restored[name] = list.length;

    WriteConfigChangeLogRequest entry;
    entry.tenantId = caller.tenantId;
    entry.changedBy = caller.userId;
    entry.configType = "backup";
    entry.configObjectId = "restore";
    entry.reason = "Restored the backup of " ~ report.createdAt;
    changeLog.writeChange(entry);
    return report;
  }

  /// A checksum is no signature: anyone can write a backup file. So restored
  /// logins must not get more than the restoring user has.
  private static void ensureLoginsAllowed(const Caller caller, Json[][string] records) {
    auto logins = records.get(AuditCollections.users, null);
    auto roleRecords = records.get(AuditCollections.roles, null);
    if (logins.length == 0 && roleRecords.length == 0)
      return;
    caller.require(Permission.usersManage);
    AuditRole[] custom;
    foreach (r; roleRecords) {
      AuditRole role;
      role.name = fieldString(r, "name");
      role.permissions = fieldStrings(r, "permissions");
      AccessPolicy.ensureMayGrant(caller, role.permissions.map!(p => toPermission(p)).array);
      custom ~= role;
    }
    foreach (u; logins)
      AccessPolicy.ensureMayGrant(caller, AccessPolicy.permissionsOf(fieldStrings(u, "roles"), custom));
  }

  /// Independent of the key order, which JSON does not define.
  private static string checksum(Json value) {
    SHA256 digest;
    digest.start();
    void feed(Json v) {
      if (v.type == Json.Type.object) {
        string[] keys;
        foreach (string k, Json _; v.byKeyValue)
          keys ~= k;
        keys.sort();
        digest.put('{');
        foreach (k; keys) {
          digest.put(Json(k).toString.representation);
          digest.put(':');
          feed(v[k]);
        }
        digest.put('}');
      } else if (v.type == Json.Type.array) {
        digest.put('[');
        foreach (Json item; v.byValue) {
          feed(item);
          digest.put(',');
        }
        digest.put(']');
      } else
        digest.put(v.toString.representation);
    }
    feed(value);
    return digest.finish().toHexString!(LetterCase.lower).idup;
  }
}
