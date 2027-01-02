# Event security profiles

## Embedded service publication (experimental)

The optional neko-protected-events DUB package consumes the pinned
[Security Foundation reference core](https://github.com/UIMSolutions/neko-security-foundation/tree/553ce710eca03dfd5037ed09634c19b939a7ab2f).
Use that exact revision in a sibling neko-security-foundation checkout next to
neko-services. Test with current LDC using `dub test --compiler=ldc2` here.
No Security Foundation code is linked into the standalone HTTP application.

Construct ProtectedPublisher once per trusted tenant, domain and topic.
Keep the raw bus and security administrator inaccessible to callers.
Register the result of publishResource(tenant, domain, topic) as a service resource
with action publish. Only service subjects are eligible. Resolve subject, device,
domain, action and unique request identity inside trusted runtime code. Never
deserialize a security context from a client. Supply evidence verifiers, trusted
time and a PolicyAdministrator with the intended state store. No default permit
or device attestation provider is installed. Test fixtures never run in production.

The reference enforcement point evaluates current evidence and consumes a one-shot
grant immediately before publishing. It can operate disconnected only as long
as the required evidence, trusted time and policy remain available and current.
Use a fresh request ID for each attempt. Reconcile uncertain outcomes by event ID.
Attempts and outcomes are appended to events/publish.jsonl in the authorized
audit scope. Initial audit failure prevents publication. A missing outcome
requires reconciliation. This is a local audit trail without immutable storage,
atomic coupling to the event commit, external attestation or automatic retention.

## Standalone HTTP broker exports

Set BUS_REQUIRE_LEASES=1 and add integer validFrom and validUntil Unix seconds
to every BUS_EXPORT_ROUTES entry, alongside its token. The interval includes
validFrom and excludes validUntil. No lease fields belong in EXPORT_ROUTE.
Invalid configuration prevents startup. Both fields are enforced whenever
present, including compatibility mode. Without the flag legacy unbounded
routes remain supported. Restart the server to replace route configuration.
This controls export peek and confirmation only. Existing producer, consumer
and admin tokens retain their previous permissions.

Each known leased route checks the server clock, stored high-water mark and
scope on every operation. The decision is appended to events/export-leases.jsonl
before processing the request. This records lease validity, not downstream
delivery. Failures prevent access. A lease expiring after remote receipt can
leave a queued event. Reconcile before retry. Protect system time, database,
backups and audit capacity. The high-water mark cannot detect snapshot rollback.
No operation revokes a payload already handed to a worker.

## Worker certificate rotation

Instead of BROKER_CA, BROKER_CERT and BROKER_KEY, set BROKER_IDENTITY_DIR to
a trusted symlink pointing to an immutable directory with ca.pem, cert.pem and
key.pem. Prepare each generation with restrictive permissions. Atomically replace
the symlink after validating the new files, keep the old directory until all
in-flight workers exit and retire the old credentials at the broker.
Each new invocation resolves the directory once. Do not mix configuration modes.
The loopback handshake test uses ephemeral certificates and exercises the Python
SSL context. Kafka uses its own client library. Test broker-specific PKI, ACLs
and revocation separately.

## Authenticated audit option

Use ProtectedPublisher.withLedger to supply a dedicated 32-byte key and a
trusted IAuditLedger. Back this interface with atomic compare-and-append and
an independently protected checkpoint for each stream. The stream is the
tenant, domain and topic resource ID. Store the exact UTF-8 JSON line including
its newline alongside the seal. To verify, recompute its uppercase SHA-256
hex digest and compare it with seal.operation, then call verifyAudit with
the trusted start and end cursors. Keep the key and checkpoint separate
from the log. Never use the fixture key or in-memory test ledger in deployment.

The ledger replaces local JSONL in this mode. If an attempt cannot be recorded
the operation is denied. A failed result record after publication means the
outcome must be reconciled. The current implementation provides a ledger port,
not a deployed immutable storage service. Default JSONL remains unchanged.
