/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Time and kind filters that run inside the storage.
module neko.services.auditlog.persistence.storages.document_tenant_store;

import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

interface ITimeQueryStore(TEntity) {
  TEntity[] query(TenantId tenantId, DocumentQuery filter);
  size_t removeOlderThan(TenantId tenantId, long before);
}

/// Index fields and content of an entity.
StoredDocument toDocument(TEntity, TMapper)(TEntity entity) {
  static if (__traits(hasMember, TEntity, "timestamp"))
    auto time = entity.timestamp;
  else
    auto time = entity.createdAt.stdTime;
  static if (__traits(hasMember, TEntity, "category"))
    auto kind = entity.category.to!string;
  else
    auto kind = "";
  return StoredDocument(entity.id.idText, time, kind, TMapper.toRecord(entity));
}

/// Connects the typed tenant repositories with a document storage.
/// TMapper provides `static Json toRecord(const TEntity)` and `static TEntity fromRecord(Json)`.
class DocumentTenantStore(TEntity, TId, TMapper) : ITenantStore!(TEntity, TId), ITimeQueryStore!TEntity {
  protected IDocumentStorage storage;
  protected string collection;

  this(IDocumentStorage storage, string collection) {
    this.storage = storage;
    this.collection = collection;
  }

  bool exists(TenantId tenantId) {
    return count(tenantId) > 0;
  }

  bool exists(TenantId tenantId, TId id) {
    StoredDocument d;
    return !id.isEmpty && storage.get(tenantId.idText, collection, id.idText, d);
  }

  bool exists(TEntity entity) {
    return exists(entity.tenantId, entity.id);
  }

  size_t count(TenantId tenantId) {
    return storage.count(tenantId.idText, collection);
  }

  size_t count(TenantId tenantId, bool delegate(TEntity) @safe predicate) {
    return filter(find(tenantId), predicate).length;
  }

  bool isEmpty(TenantId tenantId) {
    return count(tenantId) == 0;
  }

  TEntity[] filter(TEntity[] entities, bool delegate(TEntity) @safe predicate) {
    TEntity[] result;
    foreach (e; entities)
      if (predicate(e))
        result ~= e;
    return result;
  }

  TEntity[] find(TenantId tenantId, size_t offset = 0, size_t limit = 0) {
    DocumentQuery q;
    q.offset = offset;
    q.limit = limit;
    return query(tenantId, q);
  }

  TEntity find(TenantId tenantId, TId id) {
    StoredDocument d;
    if (id.isEmpty || !storage.get(tenantId.idText, collection, id.idText, d))
      return TEntity.init;
    return TMapper.fromRecord(d.content);
  }

  TEntity[] query(TenantId tenantId, DocumentQuery filter) {
    return storage.query(tenantId.idText, collection, filter).map!(d => TMapper.fromRecord(d.content)).array;
  }

  size_t removeOlderThan(TenantId tenantId, long before) {
    return storage.removeOlderThan(tenantId.idText, collection, before);
  }

  void save(TEntity entity) {
    storage.put(entity.tenantId.idText, collection, [toDocument!(TEntity, TMapper)(entity)]);
  }

  void save(TEntity[] entities) {
    StoredDocument[][string] byTenant;
    foreach (e; entities)
      byTenant[e.tenantId.idText] ~= toDocument!(TEntity, TMapper)(e);
    foreach (tenant, documents; byTenant)
      storage.put(tenant, collection, documents);
  }

  void update(TEntity entity) {
    if (exists(entity))
      save(entity);
  }

  void update(TEntity[] entities) {
    foreach (e; entities)
      update(e);
  }

  void remove(TenantId tenantId) {
    storage.replace(tenantId.idText, [collection: null]);
  }

  void remove(TenantId tenantId, TId id) {
    if (!id.isEmpty)
      storage.remove(tenantId.idText, collection, [id.idText]);
  }

  void remove(TEntity entity) {
    remove(entity.tenantId, entity.id);
  }

  void remove(TEntity[] entities) {
    foreach (e; entities)
      remove(e);
  }
}
