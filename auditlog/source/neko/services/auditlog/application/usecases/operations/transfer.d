/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.application.usecases.operations.transfer;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application;

@safe:

class TransferUseCase : ITransferUseCase {
  enum size_t maxReportedErrors = 20;

  protected IRecordArchive archive;
  protected IRecordFormat[] formats;
  protected IWriteConfigChangeUseCase changeLog;

  this(IRecordArchive archive, IRecordFormat[] formats, IWriteConfigChangeUseCase changeLog) {
    this.archive = archive;
    this.formats = formats;
    this.changeLog = changeLog;
  }

  ExportedFile exportData(const Caller caller, string collection, string format, long from, long to) {
    caller.require(Permission.dataExport);
    ensureCollection(collection);
    auto f = formatNamed(format);
    if (TimeRange(from, to).isInverted)
      throw new AuditValidationException("The start must be before the end");
    auto records = archive.read(caller.tenantId, collection, from, to);
    return ExportedFile(caller.tenantId.idText ~ "-" ~ collection ~ "." ~ f.name, f.mimeType,
      f.write(records), records.length);
  }

  ImportReport importData(const Caller caller, string collection, string format, string content, bool dryRun) {
    caller.require(Permission.dataImport);
    ensureCollection(collection);
    auto raw = formatNamed(format).read(content);

    ImportReport report;
    report.total = raw.length;
    report.dryRun = dryRun;
    Json[] fresh;
    bool[string] seen;
    foreach (i, record; raw) {
      try {
        auto n = archive.normalize(caller.tenantId, collection, record);
        auto id = fieldString(n, "id");
        if (id in seen || archive.has(caller.tenantId, collection, id))
          report.skipped++;
        else {
          seen[id] = true;
          fresh ~= n;
        }
      } catch (AuditValidationException e) {
        if (report.errors.length < maxReportedErrors)
          report.errors ~= "Record %s: %s".format(i + 1, e.msg);
      }
    }
    if (report.errors.length)
      return report;
    if (dryRun) {
      report.imported = fresh.length;
      return report;
    }
    report.imported = archive.append(caller.tenantId, collection, fresh);

    WriteConfigChangeLogRequest entry;
    entry.tenantId = caller.tenantId;
    entry.changedBy = caller.userId;
    entry.configType = "import";
    entry.configObjectId = collection;
    entry.reason = "Imported %s records".format(report.imported);
    changeLog.writeChange(entry);
    return report;
  }

  private static void ensureCollection(string collection) {
    if (!transferCollections.canFind(collection))
      throw new AuditValidationException("Unknown data set: " ~ collection);
  }

  private IRecordFormat formatNamed(string name) {
    foreach (f; formats)
      if (f.name == name)
        return f;
    throw new AuditValidationException("Unknown format: " ~ name);
  }
}
