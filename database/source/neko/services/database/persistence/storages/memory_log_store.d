/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Protocol entries and settings in memory; BlobLogStore builds on them.
module neko.services.database.persistence.storages.memory_log_store;

import neko.services.database.domain;
import neko.services.database.ports;

@safe:

/// Einträge nur im Speicher; Grundlage von BlobLogStore und Ablage für Tests.
final class MemoryLogStore : ILogStore {
    private LogEntry[][LogKind] entries; // je Art, ältester zuerst
    private ulong lastId;

    LogEntry append(LogEntry entry) {
        entry.id = ++lastId;
        entries[entry.kind] ~= entry;
        return entry;
    }

    LogPage find(LogKind kind, scope bool delegate(ref const LogEntry) @safe match, ulong before, size_t limit) {
        LogPage page;
        auto list = kind in entries;
        if (list is null)
            return page;
        foreach_reverse (ref e; *list) {
            if (!match(e))
                continue;
            ++page.total;
            if ((before == 0 || e.id < before) && page.entries.length < limit)
                page.entries ~= e;
        }
        return page;
    }

    size_t prune(LogKind kind, scope LogRetention delegate(string scope_) @safe retentionOf) {
        auto list = kind in entries;
        if (list is null)
            return 0;
        LogRetention[string] retention;
        size_t[string] kept;
        LogEntry[] survivors;
        foreach_reverse (ref e; *list) {
            auto r = e.scope_ in retention;
            if (r is null) {
                retention[e.scope_] = retentionOf(e.scope_);
                r = e.scope_ in retention;
            }
            auto count = kept.get(e.scope_, 0);
            if (count >= r.maxEntries || e.time < r.cutoff)
                continue;
            kept[e.scope_] = count + 1;
            survivors ~= e;
        }
        immutable removed = list.length - survivors.length;
        if (removed == 0)
            return 0;
        // survivors ist neuester zuerst
        LogEntry[] ordered;
        ordered.reserve(survivors.length);
        foreach_reverse (ref e; survivors)
            ordered ~= e;
        entries[kind] = ordered;
        return removed;
    }

    /// Alle Einträge einer Art, ältester zuerst.
    const(LogEntry)[] all(LogKind kind) const {
        if (auto list = kind in entries)
            return *list;
        return null;
    }

    /// Übernimmt gespeicherte Einträge mit ihren Ids (beim Laden), ältester zuerst.
    void restore(LogEntry[] loaded) {
        foreach (e; loaded) {
            entries[e.kind] ~= e;
            if (e.id > lastId)
                lastId = e.id;
        }
    }
}

/// Einstellungen nur im Speicher.
final class MemoryLogSettingsStore : ILogSettingsStore {
    LogPolicy[string] saved;

    LogPolicy[string] load() {
        return saved.dup;
    }

    void save(LogPolicy[string] policies) {
        saved = policies.dup;
    }
}
