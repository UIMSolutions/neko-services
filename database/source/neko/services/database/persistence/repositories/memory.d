/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.database.persistence.repositories.memory;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;

import uim.core.mixins.version_ : ShowModule;
mixin(ShowModule!());

@safe:

/// Ausgehender Adapter: hält alle Tabellen im Hauptspeicher.
final class MemoryTableRepository : ITableRepository {
    private ColumnTable[string] store;

    bool exists(string name) {
        return (name.toLower in store) !is null;
    }

    ColumnTable get(string name) {
        auto p = name.toLower in store;
        enforce(p, "Table not found: " ~ name);
        return *p;
    }

    void save(ColumnTable table) {
        store[table.name.toLower] = table;
    }

    void remove(string name) {
        store.remove(name.toLower);
    }

    string[] list() {
        return store.keys.sort.array;
    }
}
