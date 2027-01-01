/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.persistence.storages.mongo_document;

import vibe.data.bson : Bson;
import vibe.db.mongo.mongo : connectMongoDB, MongoClient, MongoCollection, FindOptions, UpdateOptions, IndexFlags;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.persistence;

@safe:

/// MongoDB. The database comes from the URL.
///
/// Batches are not transactional, because that needs a replica set: `replace`
/// writes the new records first and then removes the rest, so an interruption
/// leaves too much rather than too little.
class MongoDocumentStorage : IDocumentStorage {
  private MongoClient client;
  private MongoCollection documents;
  private string database;

  this(string url, string database) @trusted {
    this.database = database;
    client = connectMongoDB(url);
    documents = client.getCollection(database ~ ".auditlog_documents");
    // vibe.d expects an ObjectID in _id after an upsert, so our key has its own unique field
    documents.ensureIndex(["key": 1], IndexFlags.unique);
    documents.ensureIndex(["tenant": 1, "collection": 1, "ts": -1]);
  }

  string kind() {
    return "mongodb";
  }

  StoredDocument[] query(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) @trusted {
    FindOptions options;
    auto order = Bson.emptyObject;
    order["ts"] = Bson(-1);
    order["id"] = Bson(1);
    options.sort = order;
    if (filter.offset > 0)
      options.skip = cast(long) filter.offset;
    if (filter.limit > 0)
      options.limit = cast(long) filter.limit;
    StoredDocument[] found;
    foreach (Bson b; documents.find(selector(tenant, collection, filter), options))
      found ~= fromBson(b);
    return found;
  }

  size_t count(string tenant, string collection, DocumentQuery filter = DocumentQuery.init) @trusted {
    return cast(size_t) documents.countDocuments(selector(tenant, collection, filter));
  }

  bool get(string tenant, string collection, string id, out StoredDocument document) @trusted {
    auto b = documents.findOne(["key": Bson(keyOf(tenant, collection, id))]);
    if (b.isNull)
      return false;
    document = fromBson(b);
    return true;
  }

  void put(string tenant, string collection, StoredDocument[] items) @trusted {
    UpdateOptions options;
    options.upsert = true;
    foreach (d; items) {
      auto b = Bson.emptyObject;
      b["key"] = Bson(keyOf(tenant, collection, d.id));
      b["tenant"] = Bson(tenant);
      b["collection"] = Bson(collection);
      b["id"] = Bson(d.id);
      b["ts"] = Bson(d.timestamp);
      b["kind"] = Bson(d.kind);
      b["body"] = Bson.fromJson(d.content);
      documents.replaceOne(["key": b["key"]], b, options);
    }
  }

  size_t remove(string tenant, string collection, string[] ids) @trusted {
    auto f = selector(tenant, collection, DocumentQuery.init);
    f["id"] = Bson(["$in": Bson(ids.map!(i => Bson(i)).array)]);
    return cast(size_t) documents.deleteMany(f).deletedCount;
  }

  size_t removeOlderThan(string tenant, string collection, long before) @trusted {
    auto f = selector(tenant, collection, DocumentQuery.init);
    f["ts"] = Bson(["$lt": Bson(before)]);
    return cast(size_t) documents.deleteMany(f).deletedCount;
  }

  void replace(string tenant, StoredDocument[][string] collections) @trusted {
    foreach (name, items; collections) {
      put(tenant, name, items);
      auto f = selector(tenant, name, DocumentQuery.init);
      f["id"] = Bson(["$nin": Bson(items.map!(d => Bson(d.id)).array)]);
      documents.deleteMany(f);
    }
  }

  void ping() @trusted {
    client.getDatabase(database).runCommandChecked(Bson(["ping": Bson(1)]));
  }

  void close() @trusted {
    client.cleanupConnections();
  }

  private static string keyOf(string tenant, string collection, string id) {
    return tenant ~ "/" ~ collection ~ "/" ~ id; // "/" is in neither tenant keys nor collection names
  }

  private static Bson selector(string tenant, string collection, DocumentQuery filter) @trusted {
    auto f = Bson.emptyObject;
    f["tenant"] = Bson(tenant);
    f["collection"] = Bson(collection);
    auto time = Bson.emptyObject;
    if (filter.from > 0)
      time["$gte"] = Bson(filter.from);
    if (filter.to > 0)
      time["$lte"] = Bson(filter.to);
    if (filter.from > 0 || filter.to > 0)
      f["ts"] = time;
    if (filter.kinds.length)
      f["kind"] = Bson(["$in": Bson(filter.kinds.map!(k => Bson(k)).array)]);
    return f;
  }

  private static StoredDocument fromBson(Bson b) @trusted {
    return StoredDocument(b["id"].get!string, b["ts"].get!long, b["kind"].get!string, b["body"].toJson);
  }
}
