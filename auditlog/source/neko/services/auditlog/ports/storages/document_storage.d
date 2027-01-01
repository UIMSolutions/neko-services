/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// One stored record. `timestamp` and `kind` are copies of record fields that storages can index.
module neko.services.auditlog.ports.storages.document_storage;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;

@safe:

struct StoredDocument {
  string id;
  long timestamp; /// stdTime
  string kind; /// audit category, or ""
  Json content;
}

/// Filter for reading. Results are always newest first.
struct DocumentQuery {
  long from; /// 0 = open
  long to; /// 0 = open
  string[] kinds; /// empty = all
  size_t offset;
  size_t limit; /// 0 = no limit
}

/// Driven port: record storage. Every operation names its tenant, so an adapter
/// cannot read across tenants by accident.
interface IDocumentStorage {
  /// "memory", "file", "sqlite", "postgres" or "mongodb"
  string kind();

  StoredDocument[] query(string tenant, string collection, DocumentQuery filter = DocumentQuery.init);
  size_t count(string tenant, string collection, DocumentQuery filter = DocumentQuery.init);
  bool get(string tenant, string collection, string id, out StoredDocument document);

  /// Inserts or overwrites all documents or none.
  void put(string tenant, string collection, StoredDocument[] documents);
  size_t remove(string tenant, string collection, string[] ids);
  size_t removeOlderThan(string tenant, string collection, long before);

  /// Replaces the whole content of the named collections.
  void replace(string tenant, StoredDocument[][string] collections);

  /// Throws if the storage cannot be used right now.
  void ping();
  void close();
}
