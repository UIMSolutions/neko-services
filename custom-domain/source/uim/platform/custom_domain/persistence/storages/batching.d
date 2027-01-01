/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Document stores with batch support (ICustomDomainUnitOfWork). The file store of
/// uim.service rewrites its whole snapshot on every write; inside
/// a batch, writes go to memory only and the snapshot is written once at
/// the end — a bulk import of n records costs one file write, not n.
module uim.platform.custom_domain.persistence.storages.batching;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.persistence;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// In-memory store; batches are free.
class BatchingMemoryDocumentStore : MemoryDocumentStore, ICustomDomainUnitOfWork {
  void batch(scope void delegate() @safe work) {
    work();
  }
}

/// JSON snapshot file store that defers the snapshot write inside batches.
class BatchingFileDocumentStore : FileDocumentStore, ICustomDomainUnitOfWork {
  protected size_t depth;
  protected bool dirty;
  size_t flushes; /// snapshot writes (diagnostics, tests)

  this(string path) {
    super(path);
  }

  void batch(scope void delegate() @safe work) {
    if (depth == 0)
      reload();
    depth++;
    scope (exit)
      depth--;
    try
      work();
    catch (Exception e) {
      if (depth == 1 && dirty) { // like a rollback: back to the snapshot
        dirty = false;
        loadedText = null;
        data = null;
        reload();
      }
      throw e;
    }
    if (depth == 1 && dirty) {
      dirty = false;
      flushes++;
      flush();
    }
  }

  override void put(string collection, string tenantId, string key, Json document) {
    if (depth == 0) {
      flushes++;
      super.put(collection, tenantId, key, document);
      return;
    }
    MemoryDocumentStore.put(collection, tenantId, key, document);
    dirty = true;
  }

  override bool remove(string collection, string tenantId, string key) {
    if (depth == 0) {
      auto removed = super.remove(collection, tenantId, key);
      if (removed)
        flushes++;
      return removed;
    }
    auto removed = MemoryDocumentStore.remove(collection, tenantId, key);
    if (removed)
      dirty = true;
    return removed;
  }

  // inside a batch the memory state is authoritative (no reload from disk)
  override Json[] all(string collection, string tenantId) {
    return depth > 0 ? MemoryDocumentStore.all(collection, tenantId) : super.all(collection, tenantId);
  }

  override Json get(string collection, string tenantId, string key) {
    return depth > 0 ? MemoryDocumentStore.get(collection, tenantId, key) : super.get(collection, tenantId, key);
  }

  override size_t count(string collection, string tenantId) {
    return depth > 0 ? MemoryDocumentStore.count(collection, tenantId) : super.count(collection, tenantId);
  }
}

///
unittest {
  import std.file : tempDir, exists, rmdirRecurse;
  import std.path : buildPath, dirName;
  import std.uuid : randomUUID;

  auto file = buildPath(tempDir, "uim-sm-" ~ randomUUID.toString, "data.json");
  scope (exit)
    if (exists(dirName(file)))
      rmdirRecurse(dirName(file));
  auto store = new BatchingFileDocumentStore(file);
  store.batch(() {
    foreach (i; 0 .. 50)
      store.put("c", "t", i.to!string, Json(["i": Json(i)]));
    store.remove("c", "t", "0");
  });
  assert(store.flushes == 1 && store.count("c", "t") == 49);
  auto other = new BatchingFileDocumentStore(file); // e.g. a second process
  assert(other.count("c", "t") == 49);
  bool failed;
  try
    store.batch(() { store.put("c", "t", "1", Json.emptyObject); throw new Exception("boom"); });
  catch (Exception)
    failed = true;
  assert(failed && store.get("c", "t", "1")["i"].get!long == 1, "rolled back");
  store.put("c", "t", "x", Json.emptyObject);
  assert(store.flushes == 2 && other.count("c", "t") == 50);
}
