# Offline key relay

Build this optional DUB library beside sibling checkouts of neko-edge-foundation
and neko-integration-foundation. See database-modules.yml for the tested revisions.
It uses their UIM Foundation core 0.2.0 dependency in isolation from the full server.
Run `dub test --compiler=ldc2` here and `dub run --compiler=ldc2` in check.
Cache dependencies before disconnecting. Use a disposable HDB_TEST_POSTGRES_URL.

## Single-owner wiring

Create one KeyRelay per trusted installation, tenant and security domain. Claim the
source store first. Ensure the source was provisioned for that scope before binding.
Never construct node identity, scope or actor from client data. The node identifier
must include an installation epoch. Keep the stream.json binding with state.json.
Never reuse an identity after rollback. A new receiver expects sequence 1.
Existing queues with acknowledged history need a reconciled baseline before adoption.

```d
auto relay = new KeyRelay(node, actor, keys, authority, outboundPolicy, delivery);
relay.recordLink(LinkHealth.healthy); // only after a trusted observation
if (relay.reconnect()) {
    auto result = relay.poll(); // at most one record
}
```

Forward link loss and degradation immediately. Serialize calls, including link
observations. Refresh authenticated context on session change. Reconnection verifies
the peer. Every poll checks sync permission. The dispatch coordinator checks the
specific event before forwarding to DeliveryPort using Transport.eventBus.
A confirmed poll means either an empty queue or one acknowledged event.
Indeterminate includes dispatch denial, timeout and failed checkpoint writes.
Keep the head queued. Investigate uncertain outcomes before an explicit retry.
No timer, background retransmission or automatic conflict resolution runs.

## Receiving contract

KeyInbox is a local reference DeliveryPort for one provisioned source and one
dedicated receiving scope. Claim durable storage and enforce a single writer.
Supply the authenticated sender context and a destination policy. Changes and
the last accepted payload are stored together in a bounded 4 MiB projection.
Only an exact replay of the most recent event can repeat successfully. Gaps,
stale sequences, divergent replays and conflicting key operations are rejected.
Do not publish to multiple writers or share a receiving scope across streams.

For a remote deployment inject a trusted transport. Authenticate both endpoints,
bind the peer to its expected node, enforce the destination policy, protect the
payload and confirm only after durable acceptance. Broker enqueue alone does not
confirm application at the receiver. This package provides no network listener,
external broker, multi-writer merge, encryption or exactly-once guarantee.
The sender and receiver retain sensitive values. Protect both stores and backups.
