// SPDX-License-Identifier: Apache-2.0
module neko.services.events.edge.bridge;

import neko.integration;
import neko.services.events.edge.ports;
import std.exception : enforce;

@safe:

/// One private bus and group per authorized KeyRelay stream. Only this
/// adapter may settle the group's offsets. Never expose it to REST consumers.
final class KeyEventBridge : DeliveryPort {
    private EventBus bus;
    private DeliveryPort receiver;
    private Scope owner;
    private enum topic = "neko/offline/keys";
    private enum group = "key-inbox";

    this(EventBus bus, Scope owner, DeliveryPort receiver) {
        enforce(bus !is null && owner.valid && bus.owns(owner.tenant, owner.securityDomain) && receiver !is null, "Missing bridge context");
        this.bus = bus;
        this.receiver = receiver;
        this.owner = owner;
        bus.subscribe(topic, group);
    }

    bool deliver(DispatchRequest request) {
        if (!validRequest(request) || request.transport != Transport.eventBus ||
            request.target != "neko.offline.keys" || request.operation != "key-change.v1" ||
            request.tenant != owner.tenant || request.securityDomain != owner.securityDomain)
            return false;
        auto offset = bus.publish(topic, request.id.value, request.payload);
        if (bus.committed(topic, group) > offset) return true;
        auto head = bus.peek(topic, group);
        if (head.dead || head.offset != offset || head.id != request.id.value ||
            head.payload != request.payload) return false;
        // A timeout or refusal is indeterminate. Never discard an uncertain event.
        if (!receiver.deliver(request)) return false;
        bus.settle(topic, group, offset, head.attempt, true);
        return true;
    }
}

unittest {
    import neko.edge;
    import neko.services.database.relay;
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
    import neko.services.database.persistence.repositories.offline_keys;
    import neko.services.database.ports.model_routes;
    import neko.services.events.edge.broker;

    final class Policy : SyncAuthority, DispatchPolicy {
        bool allow;
        bool verifyReconnection(NodeScope node) { return allow; }
        bool permitsSync(NodeScope node) { return allow; }
        bool permits(TrustedContext actor, DispatchRequest event) { return allow; }
    }
    auto disk = new MemoryBlobStore;
    auto keys = new OfflineKeys(new ScopedBlobStore(disk, "src/a"));
    auto scope_ = new ScopedBlobStore(disk, "bus/a");
    auto node = NodeScope(NodeId.fromValue("station"), "a", "blue");
    auto caller = TrustedContext("worker", "a", "blue");
    auto sender = new Policy, receiver = new Policy;
    sender.allow = true;
    auto inbox = new KeyInbox(new ScopedBlobStore(disk, "dest/a"), node, caller, receiver);
    keys.write("a", ModelKind.keys, ModelRow("material", "17"), ModelWrite.create);
    foreach (step; 0 .. 2) {
        auto log = new EdgeLog(scope_, "blue");
        import std.exception : assertThrown;
        assertThrown(new KeyEventBridge(log, Scope("a", "red"), inbox));
        auto bridge = new KeyEventBridge(log, Scope("a", "blue"), inbox);
        auto relay = new KeyRelay(node, caller, keys, sender, sender, bridge);
        relay.recordLink(LinkHealth.healthy);
        assert(relay.reconnect());
        receiver.allow = step == 1;
        assert(relay.poll() == (step ? SyncOutcome.confirmed : SyncOutcome.indeterminate));
        assert(keys.pending("a").length == 1 - step);
        assert(log.committed("neko/offline/keys", "key-inbox") == step);
    }
}
