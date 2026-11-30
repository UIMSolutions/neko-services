/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Low-level storage port used by the persistence layer for snapshots.
module neko.services.logging.ports.storages;

@safe:

interface ISnapshotStorage {
  /// Load the serialized content of `collection`; false if none exists.
  bool load(string collection, out string content);
  /// Durably replace the content of `collection`.
  void store(string collection, string content);
  /// Human readable location (for diagnostics).
  string location() const;
}

/// Something that can be persisted to / restored from a snapshot storage.
interface ISnapshotable {
  string collectionName() const;
  bool isDirty() const;
  string exportSnapshot();
  void importSnapshot(string content);
}
