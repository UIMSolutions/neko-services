// SPDX-License-Identifier: Apache-2.0
module neko.services.database.relay;

import neko.edge;
import neko.integration;
import neko.services.database.persistence.repositories.offline_keys;
import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import neko.services.database.ports.storages.blobs : getText, putText;
import neko.services.database.ports.model_routes : ModelWrite, ModelRow;
import std.exception : enforce;
import std.json : J = JSONValue, JSONType, parseJSON;
import std.utf : validate;

@safe:

private enum target = "neko.offline.keys";
private enum operation = "key-change.v1";

private bool matches(NodeScope origin, TrustedContext actor) {
    return origin.valid && actor.principal.length &&
        actor.tenant == origin.tenant && actor.securityDomain == origin.securityDomain;
}

private string streamKey(NodeScope origin) {
    return J([origin.node.value, origin.tenant, origin.securityDomain]).toString();
}

private DispatchRequest envelope(NodeScope origin, KeyChange change) {
    import std.conv : to;
    enforce(origin.valid && origin.tenant == change.tenant && change.sequence > 0,
        "Invalid event scope");
    auto id = streamKey(origin) ~ "/" ~ change.sequence.to!string;
    auto payload = J.emptyObject;
    payload["node"] = origin.node.value;
    payload["sequence"] = change.sequence;
    payload["operation"] = change.operation.to!string;
    payload["key"] = change.row.id;
    payload["value"] = change.row.value;
    return DispatchRequest(RequestId.fromValue(id), Transport.eventBus, origin.tenant,
        origin.securityDomain, target, operation, payload.toString());
}

/// Single owner. Each explicit poll checks the link and policy again.
final class KeyRelay {
    private EdgeLifecycle lifecycle;
    private bool busy;

    this(NodeScope origin, TrustedContext actor, OfflineKeys source, SyncAuthority authority,
         DispatchPolicy policy, DeliveryPort destination) {
        enforce(matches(origin, actor) && source !is null, "Invalid source context");
        source.bindStream(origin.tenant, streamKey(origin));
        auto coordinator = new DispatchCoordinator(Scope(origin.tenant, origin.securityDomain),
            policy, destination);
        lifecycle = new EdgeLifecycle(origin, authority, new Pump(source, actor, coordinator));
    }

    void recordLink(LinkHealth health) { lifecycle.recordLink(health); }
    bool reconnect() { return lifecycle.completeReconnection(); }
    SyncOutcome poll() {
        if (busy) return SyncOutcome.blocked;
        busy = true;
        scope(exit) busy = false;
        return lifecycle.syncOnce();
    }

    private static final class Pump : SynchronizationPort {
        private OfflineKeys source;
        private TrustedContext actor;
        private DispatchCoordinator coordinator;

        this(OfflineKeys source, TrustedContext actor, DispatchCoordinator coordinator) {
            this.source = source;
            this.actor = actor;
            this.coordinator = coordinator;
        }

        bool synchronize(NodeScope origin) {
            auto batch = source.pending(origin.tenant);
            if (!batch.length) return true;
            auto next = batch[0];
            if (coordinator.dispatch(actor, envelope(origin, next)) != DispatchOutcome.accepted)
                return false;
            source.acknowledge(origin.tenant, next.sequence);
            return true;
        }
    }
}

/// Dedicated, single-writer receiving projection. One authenticated stream per scope.
/// Its cursor and keys advance together through one atomic blob replacement.
final class KeyInbox : DeliveryPort {
    private enum path = "offline-keys/inbox.json";
    private enum limit = 4 * 1024 * 1024;
    private ScopedBlobStore store;
    private NodeScope origin;
    private TrustedContext actor;
    private DispatchPolicy policy;
    private bool busy;

    this(ScopedBlobStore store, NodeScope origin, TrustedContext actor, DispatchPolicy policy) {
        enforce(store !is null && store.scopeName == origin.tenant && matches(origin, actor)
            && policy !is null, "Invalid receiving context");
        this.store = store;
        this.origin = origin;
        this.actor = actor;
        this.policy = policy;
    }

    private J loadState() {
        if (!store.exists(path)) {
            auto state = J.emptyObject;
            state["revision"] = 1;
            state["stream"] = streamKey(origin);
            state["sequence"] = 0;
            state["keys"] = J.emptyObject;
            state["last"] = "";
            return state;
        }
        auto bytes = store.getText(path, limit + 1);
        enforce(bytes.length <= limit, "Oversized inbox");
        validate(bytes);
        auto state = parseJSON(bytes);
        enforce(state["revision"].integer == 1 && state["stream"].str == streamKey(origin)
            && state["sequence"].integer > 0 && state["keys"].type == JSONType.object
            && state["last"].str.length, "Invalid inbox");
        return state;
    }

    bool deliver(DispatchRequest request) {
        if (busy || !validRequest(request) || request.transport != Transport.eventBus ||
            request.target != target || request.operation != operation ||
            request.tenant != origin.tenant || request.securityDomain != origin.securityDomain ||
            request.payload.length > 512 * 1024) return false;
        busy = true;
        scope(exit) busy = false;
        try {
            if (!policy.permits(actor, request)) return false;
            validate(request.payload);
            auto payload = parseJSON(request.payload, 4);
            auto sequence = payload["sequence"].integer;
            auto key = payload["key"].str;
            auto value = payload["value"].str;
            ModelWrite op;
            switch (payload["operation"].str) {
                case "create": op = ModelWrite.create; break;
                case "replace": op = ModelWrite.replace; break;
                case "remove": op = ModelWrite.remove; break;
                default: return false;
            }
            if (!key.length || key.length > 256 || value.length > 65536 ||
                (op == ModelWrite.remove && value.length)) return false;
            auto change = KeyChange(origin.tenant, sequence, op, ModelRow(key, value));
            auto expected = envelope(origin, change);
            if (request.id.value != expected.id.value || request.payload != expected.payload)
                return false;
            auto state = loadState();
            long last = state["sequence"].integer;
            if (sequence == last) return state["last"].str == request.payload;
            if (last == long.max || sequence != last + 1) return false;
            auto keys = state["keys"].objectNoRef;
            if (((key in keys) is null) != (op == ModelWrite.create)) return false;
            if (op == ModelWrite.remove) keys.remove(key);
            else keys[key] = J(value);
            state["keys"] = J(keys);
            state["sequence"] = sequence;
            state["last"] = request.payload;
            auto bytes = state.toString();
            if (bytes.length > limit) return false;
            store.putText(path, bytes);
            return true;
        } catch (Exception) {
            return false;
        }
    }
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import neko.services.database.ports.model_routes : ModelKind;
    import std.exception : assertThrown;

    final class Gate : SyncAuthority, DispatchPolicy {
        bool verify, sync, send;
        bool verifyReconnection(NodeScope node) { return verify; }
        bool permitsSync(NodeScope node) { return sync; }
        bool permits(TrustedContext caller, DispatchRequest request) { return send; }
    }
    final class Link : DeliveryPort {
        DeliveryPort receiver;
        DispatchRequest last;
        int calls;
        bool loseReceipt = true;
        bool deliver(DispatchRequest request) {
            ++calls;
            last = request;
            auto accepted = receiver.deliver(request);
            if (loseReceipt && accepted) throw new Exception("Lost confirmation");
            return accepted;
        }
    }

    auto disk = new MemoryBlobStore;
    auto local = new ScopedBlobStore(disk, "source/a");
    auto remote = new ScopedBlobStore(disk, "receiver/a");
    auto source = new OfflineKeys(local);
    auto sender = new Gate, receiver = new Gate;
    auto node = NodeScope(NodeId.fromValue("node-01"), "a", "blue");
    auto caller = TrustedContext("worker", "a", "blue");
    auto inbox = new KeyInbox(remote, node, caller, receiver);
    auto link = new Link;
    link.receiver = inbox;
    auto relay = new KeyRelay(node, caller, source, sender, sender, link);
    auto wrong = TrustedContext("worker", "a", "red");
    assertThrown(new KeyRelay(node, wrong, source, sender, sender, link));
    auto other = NodeScope(node.node, "a", "red");
    assertThrown(new KeyRelay(other, wrong, source, sender, sender, link));
    assertThrown(new KeyInbox(new ScopedBlobStore(disk, "receiver/b"), node, caller, receiver));

    auto row = ModelRow("material/Ä", "17");
    source.write("a", ModelKind.keys, row, ModelWrite.create);
    row.value = "18";
    source.write("a", ModelKind.keys, row, ModelWrite.replace);
    assert(relay.poll() == SyncOutcome.blocked);
    relay.recordLink(LinkHealth.healthy);
    assert(!relay.reconnect());
    sender.verify = true;
    assert(relay.reconnect());
    assert(relay.poll() == SyncOutcome.denied);
    sender.sync = true;
    assert(relay.poll() == SyncOutcome.indeterminate && !link.calls);
    sender.send = true;
    assert(relay.poll() == SyncOutcome.indeterminate && link.calls == 1);
    assert(!remote.exists(KeyInbox.path));
    receiver.send = true;
    assert(!inbox.deliver(envelope(node, source.pending("a")[1])));
    assert(relay.poll() == SyncOutcome.indeterminate);
    assert(source.pending("a").length == 2);
    auto first = link.last;
    assert(inbox.loadState()["keys"][row.id].str == "17");
    auto conflict = KeyChange("a", 1, ModelWrite.create, row);
    assert(!inbox.deliver(envelope(node, conflict)));
    auto forged = first;
    forged.tenant = "b";
    assert(!inbox.deliver(forged));
    forged = first;
    forged.securityDomain = "red";
    assert(!inbox.deliver(forged));
    forged = first;
    forged.payload = "{}";
    assert(!inbox.deliver(forged));

    // Reopen both stores after a committed delivery with a lost receipt.
    auto restarted = new OfflineKeys(local);
    link.receiver = new KeyInbox(remote, node, caller, receiver);
    link.loseReceipt = false;
    relay = new KeyRelay(node, caller, restarted, sender, sender, link);
    relay.recordLink(LinkHealth.healthy);
    assert(relay.poll() == SyncOutcome.blocked);
    assert(relay.reconnect());
    assert(relay.poll() == SyncOutcome.confirmed && link.last.id.value == first.id.value);
    assert(restarted.pending("a").length == 1);
    relay.recordLink(LinkHealth.limited);
    assert(relay.poll() == SyncOutcome.blocked);
    relay.recordLink(LinkHealth.healthy);
    assert(relay.reconnect());
    assert(relay.poll() == SyncOutcome.confirmed);
    assert(!inbox.deliver(first));
    assert(inbox.loadState()["keys"][row.id].str == "18");
    restarted.write("a", ModelKind.keys, row, ModelWrite.remove);
    assert(relay.poll() == SyncOutcome.confirmed);
    assert(!inbox.loadState()["keys"].objectNoRef.length);
    assert(!restarted.pending("a").length);
    auto count = link.calls;
    assert(relay.poll() == SyncOutcome.confirmed && link.calls == count);
}
