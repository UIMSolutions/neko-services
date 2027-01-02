// SPDX-License-Identifier: Apache-2.0
module neko.services.events.edge.protected_publish;

import neko.security.audit : AuditCursor, AuditEntry, sealAudit;
import neko.security.administrator : PolicyAdministrator;
import neko.security.domain;
import neko.security.enforcement;
import neko.security.evidence : PresentedProofs, ITrustedClock;
import neko.services.events.edge.ports : EventBus;
import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import neko.services.database.ports.storages.blobs : addText;
import std.exception : enforce;
import std.json : J = JSONValue;

@safe:

/// Trusted implementation atomically appends the exact JSON line and seal
/// against the expected cursor. Protect the current cursor outside log storage.
interface IAuditLedger {
    bool current(string stream, out AuditCursor cursor);
    bool append(string line, AuditEntry seal, AuditCursor expected);
}

/// Canonical scope includes the tenant because SecurityContext has no tenant field.
string publishResource(string tenant, string domain, string topic) {
    import std.digest.sha : sha256Of;
    import std.digest : toHexString;
    enforce(tenant.length && domain.length && topic.length, "Empty publishing scope");
    return "neko.events." ~ toHexString(sha256Of(J([tenant, domain, topic]).toString())).idup;
}

/// Only expose this handle to application code. Keep the underlying bus private.
/// The caller supplies verified context via trusted composition, never HTTP fields.
final class ProtectedPublisher {
    private EventBus bus;
    private PolicyAdministrator policy;
    private ITrustedClock clock;
    private ScopedBlobStore audit;
    private OperationScope binding;
    private string topic;
    private bool busy;
    private IAuditLedger ledger;
    private immutable(ubyte)[] key;

    /// Opt in at composition time. An unavailable ledger never falls back to JSONL.
    static ProtectedPublisher withLedger(EventBus bus, string tenant, string domain,
            string topic, PolicyAdministrator policy, ITrustedClock clock,
            ScopedBlobStore audit, IAuditLedger ledger, immutable(ubyte)[] key) {
        enforce(ledger !is null && key.length == 32, "Invalid audit configuration");
        auto publisher = new ProtectedPublisher(bus, tenant, domain, topic, policy, clock, audit);
        publisher.ledger = ledger;
        publisher.key = key;
        return publisher;
    }

    this(EventBus bus, string tenant, string domain, string topic, PolicyAdministrator policy,
         ITrustedClock clock, ScopedBlobStore audit) {
        enforce(bus !is null && bus.owns(tenant, domain) && policy !is null &&
            clock !is null && audit !is null && audit.scopeName == tenant, "Invalid publishing scope");
        this.bus = bus;
        this.policy = policy;
        this.clock = clock;
        this.audit = audit;
        this.topic = topic;
        this.binding = OperationScope(domain, publishResource(tenant, domain, topic),
            ResourceKind.service, "publish");
    }

    private void record(string status, const ref SecurityContext context) {
        long now;
        enforce(clock.tryNow(now) && now > 0, "Audit clock unavailable");
        auto row = J.emptyObject;
        row["time"] = now;
        row["tenant"] = audit.scopeName;
        row["domain"] = binding.securityDomain;
        row["resource"] = binding.resourceId;
        row["request"] = context.requestId.value;
        row["subject"] = context.subject.id.value;
        row["status"] = status;
        auto line = row.toString() ~ "\n";
        if (ledger is null) {
            audit.addText("events/publish.jsonl", line);
            return;
        }
        import std.digest.sha : sha256Of;
        import std.digest : toHexString;
        AuditCursor before;
        enforce(ledger.current(binding.resourceId, before), "Missing audit cursor");
        auto seal = sealAudit(key, before, binding.resourceId, context.requestId.value,
            toHexString(sha256Of(line)).idup, status, now);
        enforce(ledger.append(line, seal, before), "Audit commit failed");
    }

    private static final class Write : IProtectedOperation {
        ProtectedPublisher owner;
        string id, payload;
        bool perform(const ref SecurityContext context) {
            owner.bus.publish(owner.topic, id, payload);
            return true;
        }
    }

    EnforcementStatus publish(SecurityContext context, PresentedProofs proofs, string id, string payload) {
        if (busy) return EnforcementStatus.denied;
        busy = true;
        scope(exit) busy = false;
        try {
            record("attempt", context);
        } catch (Exception) {
            return EnforcementStatus.denied;
        }
        auto write = new Write;
        write.owner = this;
        write.id = id;
        write.payload = payload;
        auto pep = new OperationEnforcementPoint(binding, policy, write);
        auto result = context.subject.kind == SubjectKind.service ?
            pep.execute(context, proofs) : EnforcementStatus.denied;
        try {
            import std.conv : to;
            record(result.to!string, context);
        } catch (Exception) {
            // The publish may already have completed. Never automatically repeat it.
            return result == EnforcementStatus.denied ? result : EnforcementStatus.operationFailed;
        }
        return result;
    }
}

unittest {
    import neko.security.policy : Decision, AccessRequest;
    import neko.security.authorization : AuthorizationRule, PolicySnapshot;
    import neko.security.administrator : PublicationStatus;
    import neko.security.evidence;
    import neko.services.events.edge.broker;
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import neko.services.database.ports.storages.blobs : getText;
    import std.algorithm : canFind;
    import std.exception : assertThrown;

    final class Clock : ITrustedClock {
        long time = 1100;
        bool tryNow(out long now) { now = time; return true; }
    }
    final class Fixtures : IIdentityEvidenceVerifier, IDeviceEvidenceVerifier,
            IAuthorizationEvidenceProvider {
        bool verifyIdentity(const ref SecurityContext ctx, string proof, out SourceObservation obs) {
            AccessRequest req;
            if (proof != "fixture-only" || !tryAccessRequest(ctx, req)) return false;
            obs = SourceObservation(req, 1000, 1200);
            return true;
        }
        bool verifyDevice(const ref SecurityContext ctx, string proof, out SourceObservation obs) {
            return verifyIdentity(ctx, proof, obs);
        }
        bool resolveAuthorization(const ref SecurityContext ctx, out AuthorizationObservation obs) {
            SourceObservation verified;
            if (!verifyIdentity(ctx, "fixture-only", verified)) return false;
            obs = AuthorizationObservation(verified, true, [], []);
            return true;
        }
    }
    auto clock = new Clock;
    auto sources = new Fixtures;
    auto collector = new EvidenceCollector(clock, sources, sources, sources);
    auto admin = new PolicyAdministrator("edge", "blue", collector, clock);
    enum topic = "stock/change";
    auto resource = publishResource("A", "blue", topic);
    auto rule = AuthorizationRule("writer", "worker", "", resource, "publish", Decision.grant, []);
    auto snapshot = PolicySnapshot("edge", 1, "blue", 900, 1400, [rule]);
    assert(admin.publish(snapshot) == PublicationStatus.published);
    auto store = new ScopedBlobStore(new MemoryBlobStore, "sites/A");
    auto bus = new EdgeLog(store, "blue");
    bus.subscribe(topic, "check");
    auto publisher = new ProtectedPublisher(bus, "A", "blue", topic, admin, clock, store);
    assertThrown(new ProtectedPublisher(bus, "B", "blue", topic, admin, clock, store));
    auto domain = SecurityDomainId.fromValue("blue");
    auto ctx = SecurityContext(Subject(SubjectId.fromValue("worker"), domain, SubjectKind.service),
        Resource(ResourceId.fromValue(resource), domain, ResourceKind.service),
        Device(DeviceId.fromValue("station"), domain), SecurityDomain(domain),
        ActionId.fromValue("publish"), RequestId.fromValue("req1"));
    auto proofs = PresentedProofs("fixture-only", "fixture-only");
    assert(publisher.publish(ctx, proofs, "1", "sensitive") == EnforcementStatus.completed);
    assert(publisher.publish(ctx, proofs, "2", "blocked") == EnforcementStatus.denied);
    ctx.requestId = RequestId.fromValue("req2");
    auto other = ctx;
    other.resource.id = ResourceId.fromValue(publishResource("B", "blue", topic));
    assert(publisher.publish(other, proofs, "2", "blocked") == EnforcementStatus.denied);
    assert(publisher.publish(ctx, PresentedProofs.init, "2", "blocked") == EnforcementStatus.denied);
    final class Ledger : IAuditLedger {
        AuditEntry[] entries;
        AuditCursor tip;
        bool writable = true;
        bool current(string stream, out AuditCursor cursor) {
            cursor = tip;
            return true;
        }
        bool append(string line, AuditEntry seal, AuditCursor expected) {
            import std.digest.sha : sha256Of;
            import std.digest : toHexString;
            if (!writable || expected != tip || toHexString(sha256Of(line)) != seal.operation)
                return false;
            entries ~= seal;
            tip = seal.cursor;
            return true;
        }
    }
    import neko.security.audit : verifyAudit;
    auto ledger = new Ledger;
    auto key = new immutable(ubyte)[32];
    auto sealed = ProtectedPublisher.withLedger(bus, "A", "blue", topic, admin,
        clock, store, ledger, key);
    ctx.requestId = RequestId.fromValue("ledger");
    assert(sealed.publish(ctx, proofs, "1", "sensitive") == EnforcementStatus.completed);
    assert(ledger.entries.length == 2 && verifyAudit(key, resource, AuditCursor.init,
        ledger.entries, ledger.tip));
    ledger.entries[1].outcome = "denied";
    assert(!verifyAudit(key, resource, AuditCursor.init, ledger.entries, ledger.tip));
    ledger.writable = false;
    ctx.requestId = RequestId.fromValue("fail-closed");
    assert(sealed.publish(ctx, proofs, "2", "blocked") == EnforcementStatus.denied);
    clock.time = 1200;
    assert(publisher.publish(ctx, proofs, "2", "blocked") == EnforcementStatus.denied);
    bus.settle(topic, "check", 0, 0, true);
    assert(bus.peek(topic, "check").id.length == 0);
    auto log = store.getText("events/publish.jsonl");
    assert(log.canFind("completed") && log.canFind("denied") &&
        !log.canFind("fixture-only") && !log.canFind("sensitive"));
}
