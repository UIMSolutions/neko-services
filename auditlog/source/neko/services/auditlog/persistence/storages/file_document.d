/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.storages.file_document;

import std.file : exists, mkdirRecurse, readText, remove, rename, write;
import std.path : buildPath;
import std.stdio : File;
import std.string : lineSplitter;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// Local file system: one journal per tenant and collection,
/// `<dataDir>/tenants/<tenant>/<collection>.jsonl`.
///
/// A change appends lines, so writing an audit entry does not rewrite the
/// whole log. Loading replays the journal and compacts it when it holds many
/// outdated lines. A lock file keeps a second process out of the directory.
class FileDocumentStorage : MemoryDocumentStorage {
  private string dataDir;
  private File lock;
  private size_t[string] journalLines; /// path -> lines in the journal

  this(string dataDir) {
    this.dataDir = dataDir;
    () @trusted {
      mkdirRecurse(buildPath(dataDir, "tenants"));
      lock = File(buildPath(dataDir, ".lock"), "w");
      if (!lock.tryLock())
        throw new AuditLogException("The data directory '" ~ dataDir ~ "' is in use by another process");
    }();
    migrateSnapshots();
  }

  override string kind() {
    return "file";
  }

  override void put(string tenant, string collection, StoredDocument[] documents) {
    ensureLoaded(tenant, collection);
    // Disk first: if this fails, memory must not claim more than the disk holds
    append(tenant, collection, documents.map!(d => lineOf(d)).array);
    super.put(tenant, collection, documents);
  }

  override size_t remove(string tenant, string collection, string[] ids) {
    ensureLoaded(tenant, collection);
    string[] lines;
    foreach (id; ids) {
      StoredDocument d;
      if (!super.get(tenant, collection, id, d))
        continue;
      auto j = Json.emptyObject;
      j["id"] = id;
      j["deleted"] = true;
      lines ~= j.toString;
    }
    append(tenant, collection, lines);
    return super.remove(tenant, collection, ids);
  }

  override void replace(string tenant, StoredDocument[][string] collections) {
    // Write all files first, then switch: a full disk leaves the old data in place
    foreach (name, documents; collections)
      writeWhole(pathOf(tenant, name) ~ ".new", documents);
    foreach (name, documents; collections) {
      auto path = pathOf(tenant, name);
      () @trusted { rename(path ~ ".new", path); }();
      journalLines[path] = documents.length;
    }
    super.replace(tenant, collections);
  }

  override void ping() {
    () @trusted {
      auto probe = buildPath(dataDir, ".probe");
      write(probe, "ok");
      .remove(probe);
    }();
  }

  override void close() {
    () @trusted { lock.close(); }();
  }

  protected override void ensureLoaded(string tenant, string collection) {
    auto path = pathOf(tenant, collection);
    if (path in journalLines)
      return;
    StoredDocument[string] found;
    size_t lines;
    bool damaged;
    if (path.exists)
      foreach (line; (() @trusted => readText(path))().lineSplitter) {
        if (line.length == 0)
          continue;
        if (damaged) // only the last line can be cut off by a crash
          throw new AuditLogException("The journal " ~ path ~ " is damaged at line " ~ lines.to!string);
        lines++;
        Json j;
        try
          j = parseJsonString(line);
        catch (Exception) {
          damaged = true;
          continue;
        }
        auto id = fieldString(j, "id");
        if (fieldBool(j, "deleted"))
          found.remove(id);
        else
          found[id] = StoredDocument(id, fieldLong(j, "ts"), fieldString(j, "kind"), j["doc"]);
      }
    data.require(tenant)[collection] = found;
    journalLines[path] = lines;
    if (damaged)
      logWarn("auditlog: dropped an incomplete last line of %s", path);
    if (damaged || lines > 1000 && lines > found.length * 2) {
      writeWhole(path ~ ".new", found.byValue.array);
      () @trusted { rename(path ~ ".new", path); }();
      journalLines[path] = found.length;
    }
  }

  private string pathOf(string tenant, string collection) {
    // The use cases check tenant keys too; a path must never depend on that alone
    if (tenant != systemTenant && !isValidTenantKey(tenant))
      throw new AuditValidationException("Invalid tenant id");
    return buildPath(dataDir, "tenants", tenant, collection ~ ".jsonl");
  }

  private static string lineOf(StoredDocument d) {
    auto j = Json.emptyObject;
    j["id"] = d.id;
    j["ts"] = d.timestamp;
    j["kind"] = d.kind;
    j["doc"] = d.content;
    return j.toString;
  }

  private void append(string tenant, string collection, string[] lines) {
    if (lines.length == 0)
      return;
    auto path = pathOf(tenant, collection);
    () @trusted {
      mkdirRecurse(buildPath(dataDir, "tenants", tenant));
      auto f = File(path, "a");
      f.rawWrite(lines.join("\n") ~ "\n");
      f.close(); // throws if the data did not reach the file
    }();
    journalLines[path] = journalLines.get(path, 0) + lines.length;
  }

  private void writeWhole(string path, StoredDocument[] documents) {
    import std.path : dirName;

    () @trusted {
      mkdirRecurse(path.dirName);
      auto f = File(path, "w");
      foreach (d; documents)
        f.rawWrite(lineOf(d) ~ "\n");
      f.close();
    }();
  }

  /// Earlier versions kept one `<collection>.json` for all tenants together.
  private void migrateSnapshots() {
    foreach (name; backupCollections) {
      auto old = buildPath(dataDir, name ~ ".json");
      if (!old.exists)
        continue;
      auto snapshot = parseJsonString((() @trusted => readText(old))());
      StoredDocument[][string] byTenant;
      if (snapshot.type == Json.Type.object && "records" in snapshot)
        foreach (Json r; snapshot["records"].byValue) {
          auto time = "timestamp" in r ? fieldLong(r, "timestamp") : fieldLong(r, "createdAt");
          byTenant[fieldString(r, "tenantId")] ~= StoredDocument(fieldString(r, "id"), time,
            fieldString(r, "category"), r);
        }
      foreach (tenant, documents; byTenant)
        put(tenant, name, documents);
      () @trusted { rename(old, old ~ ".migrated"); }();
      logInfo("auditlog: moved %s into per-tenant journals", old);
    }
  }
}
