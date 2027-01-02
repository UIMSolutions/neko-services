// SPDX-License-Identifier: Apache-2.0
module neko.services.events.edge.broker;

public import neko.services.events.edge.ports;
import neko.services.database.ports.storages.blobs : getText, putText;
import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import std.json : J = JSONValue, parseJSON;
import std.exception : enforce;
import std.utf : validate;

@safe:

private bool validName(string name, bool topic = false) {
    import std.ascii : isAlphaNum;
    if (!name.length || name.length > 150) return false;
    bool start = true, slash;
    foreach (char c; name) {
        if (topic && c == '/' && !start) {
            start = slash = true;
        } else {
            if (!(isAlphaNum(c) || c == '_' || c == '-' || c == '.')) return false;
            start = false;
        }
    }
    return !start && (!topic || slash);
}

/// One synchronous owner. Each operation reads a fresh snapshot so a failed
/// replacement never advances a cursor in process memory.
final class EdgeLog : EventBus {
    private enum path = "events/edge-v1.json";
    private enum limit = 8 * 1024 * 1024;
    private ScopedBlobStore store;
    private string domain;

    this(ScopedBlobStore store, string domain) {
        enforce(store !is null && validName(store.scopeName) && validName(domain), "Invalid scope");
        this.store = store;
        this.domain = domain;
        load();
    }

    bool owns(string tenant, string domain) const {
        return tenant == store.scopeName && domain == this.domain;
    }

    private J load() {
        if (!store.exists(path)) {
            auto state = J.emptyObject;
            state["tenant"] = store.scopeName;
            state["domain"] = domain;
            state["version"] = 1;
            state["topics"] = J.emptyObject;
            return state;
        }
        auto bytes = store.getText(path, limit + 1);
        enforce(bytes.length <= limit, "Oversized event log");
        validate(bytes);
        auto state = parseJSON(bytes, 10);
        enforce(state["tenant"].str == store.scopeName && state["domain"].str == domain &&
            state["version"].integer == 1, "Event scope mismatch");
        foreach (topic, data; state["topics"].objectNoRef) {
            enforce(validName(topic, true), "Invalid topic");
            foreach (group, cursor; data["groups"].objectNoRef) {
                auto pos = cursor["next"].integer;
                enforce(validName(group) && pos >= 0 && pos <= data["events"].arrayNoRef.length &&
                    cursor["attempt"].integer >= 0 && cursor["failures"].integer >= 0 &&
                    cursor["failures"].integer <= 3, "Invalid cursor");
            }
        }
        return state;
    }

    private void save(J state) {
        auto bytes = state.toString();
        enforce(bytes.length <= limit, "Event log full");
        store.putText(path, bytes);
    }

    void subscribe(string topic, string group) {
        enforce(validName(topic, true) && validName(group), "Invalid subscription");
        auto state = load();
        if (topic !in state["topics"].objectNoRef) {
            auto data = J.emptyObject;
            data["events"] = J(cast(J[]) null);
            data["groups"] = J.emptyObject;
            state["topics"][topic] = data;
        }
        if (group in state["topics"][topic]["groups"].objectNoRef) return;
        auto cursor = J.emptyObject;
        cursor["next"] = 0;
        cursor["attempt"] = 0;
        cursor["failures"] = 0;
        state["topics"][topic]["groups"][group] = cursor;
        save(state);
    }

    long publish(string topic, string id, string payload) {
        enforce(validName(topic, true) && id.length && id.length <= 4096 &&
            payload.length <= 524288, "Invalid event");
        validate(id);
        validate(payload);
        auto state = load();
        auto events = state["topics"][topic]["events"].arrayNoRef;
        foreach (i, event; events) {
            if (event["id"].str != id) continue;
            enforce(event["payload"].str == payload, "Divergent replay");
            return cast(long)i;
        }
        auto event = J.emptyObject;
        event["id"] = id;
        event["payload"] = payload;
        events ~= event;
        state["topics"][topic]["events"] = J(events);
        // Reserve room for cursor growth even when ingress reaches capacity.
        enforce(state.toString().length <= limit - 65536, "Ingress full");
        save(state);
        return cast(long)events.length - 1;
    }

    long committed(string topic, string group) {
        return load()["topics"][topic]["groups"][group]["next"].integer;
    }

    Message peek(string topic, string group) {
        auto data = load()["topics"][topic];
        auto cursor = data["groups"][group];
        auto next = cursor["next"].integer;
        auto events = data["events"].arrayNoRef;
        if (next == events.length) return Message.init;
        auto event = events[cast(size_t)next];
        return Message(event["id"].str, event["payload"].str, next,
            cursor["attempt"].integer, cursor["failures"].integer == 3);
    }

    void settle(string topic, string group, long offset, long attempt, bool accepted) {
        auto state = load();
        auto data = state["topics"][topic];
        auto cursor = data["groups"][group];
        auto failures = cursor["failures"].integer;
        enforce(cursor["next"].integer == offset && offset < data["events"].arrayNoRef.length &&
            cursor["attempt"].integer == attempt && attempt < long.max && failures < 3,
            "Stale or quarantined event");
        cursor["attempt"] = attempt + 1;
        cursor["failures"] = accepted ? 0L : failures + 1;
        if (accepted) cursor["next"] = offset + 1;
        state["topics"][topic]["groups"][group] = cursor;
        save(state);
    }

    void retry(string topic, string group, long offset) {
        auto state = load();
        auto cursor = state["topics"][topic]["groups"][group];
        enforce(cursor["next"].integer == offset && cursor["failures"].integer == 3,
            "No matching dead letter");
        cursor["failures"] = 0;
        state["topics"][topic]["groups"][group] = cursor;
        save(state);
    }

    string status() {
        J[] rows;
        foreach (topic, data; load()["topics"].objectNoRef)
            foreach (group, cursor; data["groups"].objectNoRef) {
                auto row = J.emptyObject;
                row["topic"] = topic;
                row["group"] = group;
                row["next"] = cursor["next"];
                row["lag"] = cast(long)data["events"].arrayNoRef.length - cursor["next"].integer;
                row["dead"] = cursor["failures"].integer == 3;
                rows ~= row;
            }
        return J(rows).toString();
    }
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import std.exception : assertThrown;
    auto disk = new MemoryBlobStore;
    auto a = new ScopedBlobStore(disk, "sites/a");
    auto bus = new EdgeLog(a, "blue");
    enum t = "inventory/changes";
    assertThrown(bus.subscribe("bad/*", "x"));
    bus.subscribe(t, "one");
    bus.subscribe(t, "two");
    assert(bus.publish(t, "01", "v") == 0);
    assert(bus.publish(t, "01", "v") == 0);
    assertThrown(bus.publish(t, "01", "other"));
    assertThrown(new EdgeLog(a, "red"));
    assertThrown(new EdgeLog(new ScopedBlobStore(disk, "sites/b"), "blue").peek(t, "one"));
    foreach (i; 0 .. 3) bus.settle(t, "one", 0, i, false);
    bus = new EdgeLog(a, "blue");
    assert(bus.peek(t, "one").dead && !bus.peek(t, "two").dead);
    assertThrown(bus.settle(t, "one", 0, 3, true));
    bus.retry(t, "one", 0);
    assertThrown(bus.settle(t, "one", 0, 2, true));
    bus.settle(t, "one", 0, 3, true);
    bus.subscribe(t, "one");
    assert(bus.committed(t, "one") == 1 && bus.committed(t, "two") == 0);
    assert(!bus.peek(t, "one").id.length);
}
