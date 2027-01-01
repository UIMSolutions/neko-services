// SPDX-License-Identifier: Apache-2.0
module neko.services.database.persistence.repositories.offline_keys;

import neko.services.database.ports.model_routes;
import neko.services.database.ports.storages.blobs : getText, putText;
import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import std.exception : enforce;
import std.json : J = JSONValue, JSONType, parseJSON;
import std.utf : validate;

@safe:

struct KeyChange {
    string tenant;
    long sequence;
    ModelWrite operation;
    ModelRow row;
}

/// One claimed writer per tenant. Run synchronously on the owning thread.
/// Changes and pending messages share one atomic replacement.
final class OfflineKeys : IModelRepository {
    private enum path = "offline-keys/state.json";
    private enum limit = 4 * 1024 * 1024;
    private ScopedBlobStore storage;

    this(ScopedBlobStore storage) {
        enforce(storage !is null && storage.scopeName.length, "Missing tenant scope");
        this.storage = storage;
    }

    private J loadState(string tenant, ModelKind kind) {
        enforce(kind == ModelKind.keys && tenant == storage.scopeName, "Invalid key scope");
        if (!storage.exists(path)) {
            auto state = J.emptyObject;
            state["revision"] = 1;
            state["tenant"] = tenant;
            state["sequence"] = 0;
            state["keys"] = J.emptyObject;
            state["pending"] = J(cast(J[]) null);
            return state;
        }
        auto bytes = storage.getText(path, limit + 1);
        enforce(bytes.length <= limit, "Oversized key state");
        validate(bytes);
        auto state = parseJSON(bytes);
        enforce(state["tenant"].str == tenant && state["revision"].integer == 1 &&
            state["keys"].type == JSONType.object && state["sequence"].integer >= 0,
            "Invalid key state");
        auto events = state["pending"].arrayNoRef;
        long previous = state["sequence"].integer - cast(long) events.length;
        enforce(previous >= 0, "Invalid event count");
        foreach (event; events) {
            enforce(event["seq"].integer == ++previous &&
                event["op"].integer >= ModelWrite.min && event["op"].integer <= ModelWrite.max &&
                event["id"].str.length && event["value"].type == JSONType.string,
                "Invalid pending change");
        }
        return state;
    }

    private void save(J state) {
        auto bytes = state.toString;
        enforce(bytes.length <= limit, "Key store full");
        storage.putText(path, bytes);
    }

    ModelRow[] list(string tenant, ModelKind kind) {
        import std.algorithm : sort;
        ModelRow[] rows;
        foreach (key, value; loadState(tenant, kind)["keys"].objectNoRef)
            rows ~= ModelRow(key, value.str);
        rows.sort!((a,b) => a.id < b.id);
        return rows;
    }

    ModelRow write(string tenant, ModelKind kind, ModelRow row, ModelWrite op) {
        auto state = loadState(tenant, kind);
        enforce(row.id.length && row.id.length <= 256 && row.value.length <= 65536 &&
            op >= ModelWrite.min && op <= ModelWrite.max, "Invalid key change");
        validate(row.id);
        validate(row.value);
        auto keys = state["keys"].objectNoRef;
        enforce(((row.id in keys) is null) == (op == ModelWrite.create), "Key conflict");
        if (op == ModelWrite.remove) {
            keys.remove(row.id);
            row.value = "";
        } else keys[row.id] = J(row.value);
        state["keys"] = J(keys);
        auto last = state["sequence"].integer;
        enforce(last < long.max, "Sequence exhausted");
        state["sequence"] = last + 1;
        auto event = J.emptyObject;
        event["seq"] = last + 1;
        event["op"] = cast(int) op;
        event["id"] = row.id;
        event["value"] = row.value;
        auto events = state["pending"].arrayNoRef;
        events ~= event;
        state["pending"] = J(events);
        save(state);
        return row;
    }

    /// Pin this writer to one trusted installation and security scope before export.
    /// Call only from the authorized composition root, never from request data.
    void bindStream(string tenant, string identity) {
        enforce(tenant == storage.scopeName && identity.length && identity.length <= 2048,
            "Invalid stream binding");
        validate(identity);
        enum binding = "offline-keys/stream.json";
        if (storage.exists(binding)) {
            enforce(storage.getText(binding, 2049) == identity, "Stream binding mismatch");
        } else {
            storage.putText(binding, identity);
        }
    }

    KeyChange[] pending(string tenant) {
        KeyChange[] changes;
        foreach (event; loadState(tenant, ModelKind.keys)["pending"].arrayNoRef)
            changes ~= KeyChange(tenant, event["seq"].integer, cast(ModelWrite) event["op"].integer,
                ModelRow(event["id"].str, event["value"].str));
        return changes;
    }

    void acknowledge(string tenant, long sequence) {
        auto state = loadState(tenant, ModelKind.keys);
        auto events = state["pending"].arrayNoRef;
        enforce(events.length && events[0]["seq"].integer == sequence, "Unexpected acknowledgment");
        state["pending"] = J(events[1 .. $]);
        save(state);
    }
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import std.exception : assertThrown;
    auto store = new MemoryBlobStore;
    auto scopeA = new ScopedBlobStore(store, "tenants/a");
    auto keys = new OfflineKeys(scopeA);
    enum kind = ModelKind.keys;
    auto row = ModelRow("ä", "value");
    assertThrown(keys.write("b", kind, row, ModelWrite.create));
    assertThrown(keys.write("a", ModelKind.nodes, row, ModelWrite.create));
    assertThrown(keys.write("a", kind, row, ModelWrite.replace));
    keys.write("a", kind, row, ModelWrite.create);
    assertThrown(keys.write("a", kind, row, ModelWrite.create));
    row.value = "changed";
    keys.write("a", kind, row, ModelWrite.replace);
    assert(keys.list("a", kind) == [row]);
    assertThrown(keys.acknowledge("a", 2));
    keys.acknowledge("a", 1);
    keys.write("a", kind, row, ModelWrite.remove);
    assert(keys.list("a", kind).length == 0);
    auto events = new OfflineKeys(scopeA).pending("a");
    assert(events.length == 2 && events[0].sequence == 2 && events[0].row == row);
    assert(events[1].operation == ModelWrite.remove && events[1].row.value == "");
    scopeA.putText(OfflineKeys.path, "{}");
    assertThrown(keys.write("a", kind, row, ModelWrite.create));
    assert(scopeA.getText(OfflineKeys.path) == "{}");
}
