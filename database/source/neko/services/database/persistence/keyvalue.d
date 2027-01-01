/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Suel (aka UIManufaktur)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UIManufaktur)
*****************************************************************************************************************/
// Adapted for Neko Database from uim-databases. See docs/uim-databases.md.
module neko.services.database.persistence.keyvalue;

import std.datetime;
import std.typecons : Nullable;

@safe:

/// Key-Value Store Interface
interface IKVStore {
  /// Get a value by key
  string get(string key);

  /// Set a key-value pair
  void set(string key, string value);

  /// Delete a key
  void remove(string key);

  /// Check if key exists
  bool exists(string key) const;

  /// Get all keys
  string[] keys() const;

  /// Get key count
  size_t count() const;

  /// Clear all data
  void clear();

  /// Get multiple values
  string[string] multiGet(string[] keys);

  /// Set multiple values
  void multiSet(string[string] pairs);
}

/// Exception thrown when a key is not found
class KeyNotFoundException : Exception {
  this(string key, string file = __FILE__, size_t line = __LINE__) {
    super("Key not found: " ~ key, file, line);
  }
}

/// In-memory key-value store for one caller-owned scope
class KVStore : IKVStore {
  this(string name = "default") {
    _name = name;
  }

  private {
    string _name;
    string[string] _data;
    KVMetadata[string] _metadata;
  }

  /// Store name
  string name() const {
    return _name;
  }

  /// Reading a checkpoint must not update last-access metadata.
  string[string] entries() const {
    string[string] snapshot;
    foreach (key, value; _data) snapshot[key] = value;
    return snapshot;
  }

  package(neko.services.database) void restoreEntry(string key, string value, KVMetadata meta) {
    import std.exception : enforce;
    enforce(key !in _data, "Duplicate snapshot key");
    _data[key] = value;
    _metadata[key] = meta;
  }

  /// Get a value by key
  override string get(string key) {
    if (key !in _data) {
      throw new KeyNotFoundException(key);
    }
    auto meta = _metadata[key];
    meta.lastAccess = Clock.currTime();
    _metadata[key] = meta;
    return _data[key];
  }

  /// Set a key-value pair
  override void set(string key, string value) {
    auto now = Clock.currTime();
    _data[key] = value;
    _metadata[key] = KVMetadata(_metadata.get(key, KVMetadata(now, now)).created, now);
  }

  /// Delete a key
  override void remove(string key) {
    if (key !in _data) {
      throw new KeyNotFoundException(key);
    }
    _data.remove(key);
    _metadata.remove(key);
  }

  /// Check if key exists
  override bool exists(string key) const {
    return (key in _data) !is null;
  }

  /// Get all keys
  override string[] keys() const {
    return _data.keys;
  }

  /// Get key count
  override size_t count() const {
    return _data.length;
  }

  /// Clear all data
  override void clear() {
    _data.clear();
    _metadata.clear();
  }

  /// Get multiple values
  override string[string] multiGet(string[] keys) {
    string[string] result;
    foreach (key; keys) {
      try {
        result[key] = get(key);
      } catch (KeyNotFoundException) {
        // Skip missing keys
      }
    }
    return result;
  }

  /// Set multiple values
  override void multiSet(string[string] pairs) {
    foreach (key, value; pairs) {
      set(key, value);
    }
  }

  /// Get metadata for a key
  KVMetadata getMetadata(string key) const {
    if (key !in _metadata) {
      throw new KeyNotFoundException(key);
    }
    return _metadata[key];
  }

  /// Get store statistics
  StoreStats getStats() const {
    StoreStats stats;
    stats.totalKeys = _data.length;
    foreach (meta; _metadata) {
      if (stats.oldestAccess.isNull || meta.lastAccess < stats.oldestAccess.get) {
        stats.oldestAccess = meta.lastAccess;
      }
      if (stats.newestAccess.isNull || meta.lastAccess > stats.newestAccess.get) {
        stats.newestAccess = meta.lastAccess;
      }
    }
    return stats;
  }
}

/// Metadata for each key-value entry
struct KVMetadata {
  SysTime created;
  SysTime lastAccess;
}

/// Store statistics
struct StoreStats {
  size_t totalKeys;
  Nullable!SysTime oldestAccess;
  Nullable!SysTime newestAccess;
}
unittest {
  import std.exception : assertThrown;
  auto a = new KVStore;
  auto b = new KVStore;
  a.multiSet(["one":"1", "two":"2"]);
  auto snapshot = a.entries();
  snapshot["one"] = "modified";
  assert(a.entries()["one"] == "1");
  assert(a.multiGet(["one", "missing"]) == ["one":"1"]);
  assert(!b.exists("one"));
  auto stats = a.getStats();
  assert(stats.totalKeys == 2 && stats.oldestAccess.get <= stats.newestAccess.get);
  a.remove("one");
  assertThrown!KeyNotFoundException(a.get("one"));
  a.clear();
  assert(a.count == 0 && a.getStats().oldestAccess.isNull);
}
