/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.persistence.storages.memory;

import neko.services.documents.ports.storages;

@safe:

/// Volatile storage (tests, "memory" mode).
class MemorySnapshotStorage : ISnapshotStorage {
  private string[string] data;

  bool load(string collection, out string content) {
    if (auto v = collection in data) {
      content = *v;
      return true;
    }
    return false;
  }

  void store(string collection, string content) {
    data[collection] = content;
  }

  string location() const {
    return "memory";
  }
}
