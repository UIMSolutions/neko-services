/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Generic repository over a document collection.
module uim.platform.translation.persistence.repositories.document;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

class DocumentRepository(TEntity, TId, alias toRecord, alias fromRecord) : IEntityRepository!(TEntity, TId) {
  protected IDocumentStore store;
  protected string collection;

  this(IDocumentStore store, string collection) {
    this.store = store;
    this.collection = collection;
  }

  TEntity[] findAll(TenantId tenantId) {
    TEntity[] entities;
    foreach (doc; store.all(collection, tenantId.value))
      entities ~= fromRecord(doc);
    entities.sort!((a, b) => a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id.value < b.id.value);
    return entities;
  }

  TEntity findById(TenantId tenantId, TId id) {
    if (id.isNull)
      return TEntity.init;
    auto doc = store.get(collection, tenantId.value, id.value);
    return doc.type == Json.Type.object ? fromRecord(doc) : TEntity.init;
  }

  bool existsById(TenantId tenantId, TId id) {
    return !id.isNull && store.get(collection, tenantId.value, id.value).type == Json.Type.object;
  }

  size_t countAll(TenantId tenantId) {
    return store.count(collection, tenantId.value);
  }

  void save(TEntity entity) {
    store.put(collection, entity.tenantId.value, entity.id.value, toRecord(entity));
  }

  bool removeById(TenantId tenantId, TId id) {
    return store.remove(collection, tenantId.value, id.value);
  }

  /// Entities whose text field has a value, without decoding the others.
  protected TEntity[] whereField(TenantId tenantId, string field, string value) {
    TEntity[] result;
    foreach (doc; store.all(collection, tenantId.value))
      if (textField(doc, field) == value)
        result ~= fromRecord(doc);
    result.sort!((a, b) => a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id.value < b.id.value);
    return result;
  }

  /// Entities of the tenant matching a predicate.
  protected TEntity[] where(TenantId tenantId, scope bool delegate(const TEntity) @safe predicate) {
    TEntity[] result;
    foreach (e; findAll(tenantId))
      if (predicate(e))
        result ~= e;
    return result;
  }

  /// Any entity matching a predicate (used for unique attributes; unordered).
  protected TEntity first(TenantId tenantId, scope bool delegate(const TEntity) @safe predicate) {
    foreach (doc; store.all(collection, tenantId.value)) {
      auto e = fromRecord(doc);
      if (predicate(e))
        return e;
    }
    return TEntity.init;
  }
}
