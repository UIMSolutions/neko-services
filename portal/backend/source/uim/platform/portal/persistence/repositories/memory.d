/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// In-memory repository (tests, `storage=memory`).
module uim.platform.portal.persistence.repositories.memory;

import uim.platform.portal.ports.repositories;

@safe:

class MemoryRepository(T, TId) : IRepository!(T, TId) {
  protected T[string] items;

  T[] all() {
    return items.values;
  }

  bool tryGet(TId id, out T entity) {
    if (auto p = id.value in items) {
      entity = *p;
      return true;
    }
    return false;
  }

  void save(T entity) {
    items[entity.id.value] = entity;
  }

  bool remove(TId id) {
    return items.remove(id.value);
  }

  size_t count() {
    return items.length;
  }
}
