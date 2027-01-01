/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// MongoDB storage (vibe.db.mongo): one MongoDB collection per document
/// collection ("cd.domains", …); a document is
///
///   { _id: "<tenant>/<key>", tenant, key, doc: { …the record… } }
///
/// The records are flat JSON objects with well-known keys (contents are
/// JSON texts), so they map to BSON without escaping. Writes are immediate
/// and a batch is not a transaction: that would need a replica set. Use cases
/// that must not stop halfway (restore) put the former state back themselves.
module uim.platform.custom_domain.persistence.storages.mongo;

import vibe.db.mongo.mongo : connectMongoDB;
import vibe.db.mongo.client : MongoClient;
import vibe.db.mongo.database : MongoDatabase;
import vibe.db.mongo.collection : MongoCollection;
import vibe.data.bson : Bson;
import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

class MongoDocumentStore : IDocumentStore, ICustomDomainUnitOfWork {
  protected MongoClient client;
  protected MongoDatabase database;
  protected string databaseName;
  protected bool[string] indexed;

  /// uri: "mongodb://host:27017" (credentials and options as in the MongoDB URI format).
  this(string uri, string databaseName) @trusted {
    enforce(databaseName.length > 0, "storage 'mongodb' needs a mongoDatabase");
    this.databaseName = databaseName;
    client = connectMongoDB(uri);
    database = client.getDatabase(databaseName);
    cast(void) count("cd.tenants", ""); // fail at the start, not at the first request
  }

  string name() const {
    return databaseName;
  }

  protected MongoCollection coll(string collection) @trusted {
    auto c = database[collection];
    if (collection !in indexed) {
      indexed[collection] = true;
      try {
        import vibe.db.mongo.collection : IndexModel;

        IndexModel model;
        model.keys = Bson(["tenant": Bson(1)]);
        c.createIndex(model);
      } catch (Exception) {
        // an index is an optimization; older servers or missing rights must not stop the service
      }
    }
    return c;
  }

  protected static string documentId(string tenantId, string key) {
    return tenantId ~ "/" ~ key;
  }

  // ── IDocumentStore ────────────────────────────────────────────────────────

  Json[] all(string collection, string tenantId) @trusted {
    Json[] docs;
    foreach (b; coll(collection).find(["tenant": tenantId]))
      docs ~= b["doc"].toJson;
    return docs;
  }

  Json get(string collection, string tenantId, string key) @trusted {
    auto b = coll(collection).findOne(["_id": documentId(tenantId, key)]);
    if (b.isNull)
      return Json(null);
    return b["doc"].toJson;
  }

  void put(string collection, string tenantId, string key, Json document) @trusted {
    auto b = Bson.emptyObject;
    b["_id"] = Bson(documentId(tenantId, key));
    b["tenant"] = Bson(tenantId);
    b["key"] = Bson(key);
    b["doc"] = Bson.fromJson(document);
    // replace, else insert: vibe.d's upsert expects ObjectID keys, ours are texts
    auto c = coll(collection);
    auto filter = ["_id": documentId(tenantId, key)];
    if (c.replaceOne(filter, b).matchedCount > 0)
      return;
    try
      c.insertOne(b);
    catch (Exception e) {
      // another instance inserted it in between: replace that one
      if (c.replaceOne(filter, b).matchedCount == 0)
        throw e;
    }
  }

  bool remove(string collection, string tenantId, string key) @trusted {
    return coll(collection).deleteOne(["_id": documentId(tenantId, key)]).deletedCount > 0;
  }

  size_t count(string collection, string tenantId) @trusted {
    return cast(size_t) coll(collection).countDocuments(["tenant": tenantId]);
  }

  // ── ICustomDomainUnitOfWork ────────────────────────────────────────────────────────

  void batch(scope void delegate() @safe work) {
    work();
  }
}
