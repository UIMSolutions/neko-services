/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Volatile storage, for tests and quick starts.
module neko.services.auditlog.persistence.storages.memory_document;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

class MemoryDocumentStorage : IDocumentStorage {
  protected StoredDocument[string][string][string] data; /// tenant, collection, id

  string kind() {
    return "memory";
  }

  /// Hook for subclasses: makes sure the collection is loaded.
  protected void ensureLoaded(string tenant, string collection) {
  }

  StoredDocument[] query(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) {
    auto found = select(tenant, collection, filter);
    found.sort!((a, b) => a.timestamp != b.timestamp ? a.timestamp > b.timestamp : a.id < b.id);
    if (filter.offset >= found.length)
      return null;
    found = found[filter.offset .. $];
    return filter.limit > 0 && found.length > filter.limit ? found[0 .. filter.limit] : found;
  }

  size_t count(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) {
    return select(tenant, collection, filter).length;
  }

  bool get(string tenant, string collection, string id, out StoredDocument document) {
    ensureLoaded(tenant, collection);
    if (auto t = tenant in data)
      if (auto c = collection in *t)
        if (auto d = id in *c) {
          document = *d;
          return true;
        }
    return false;
  }

  void put(string tenant, string collection, StoredDocument[] documents) {
    ensureLoaded(tenant, collection);
    foreach (d; documents)
      data.require(tenant).require(collection)[d.id] = d;
  }

  size_t remove(string tenant, string collection, string[] ids) {
    ensureLoaded(tenant, collection);
    size_t removed;
    if (auto t = tenant in data)
      if (auto c = collection in *t)
        foreach (id; ids)
          if ((*c).remove(id))
            removed++;
    return removed;
  }

  size_t removeOlderThan(string tenant, string collection, long before) {
    string[] ids;
    foreach (d; select(tenant, collection, DocumentQuery.init))
      if (d.timestamp < before)
        ids ~= d.id;
    return ids.length ? remove(tenant, collection, ids) : 0;
  }

  void replace(string tenant, StoredDocument[][string] collections) {
    foreach (name, documents; collections) {
      StoredDocument[string] fresh;
      foreach (d; documents)
        fresh[d.id] = d;
      data.require(tenant)[name] = fresh;
    }
  }

  void ping() {
  }

  void close() {
  }

  private StoredDocument[] select(string tenant, string collection, DocumentQuery filter) {
    ensureLoaded(tenant, collection);
    StoredDocument[] found;
    auto range = TimeRange(filter.from, filter.to);
    if (auto t = tenant in data)
      if (auto c = collection in *t)
        foreach (d; c.byValue)
          if (range.contains(d.timestamp) && (filter.kinds.length == 0 || filter.kinds.canFind(d.kind)))
            found ~= d;
    return found;
  }
}
