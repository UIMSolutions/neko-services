# Neko Event Bus – bounded edge profile

Use this profile for small disconnected installations. The existing Event Mesh
backend remains responsible for wildcard routing, webhooks, OData and UI5.
The SQLite or PostgreSQL log here uses exact topics, one ordered partition per topic, one
consumer owner per group and a separate process and file per tenant/domain.
There is no automatic conversion from Event Mesh snapshots.

## Modes

* Embedded: depend on this directory with DUB and construct EdgeLog over an
  authorized ScopedBlobStore. Claim the parent once. Serialize all access.
* Modular: inject EventBus. The optional bridge package implements DeliveryPort
  against that port. Use a private, dedicated log for each KeyRelay stream.
  Only the bridge may settle its key-inbox group. A successful KeyInbox receipt
  advances the offset. A refusal keeps the event pending for explicit retry.
  Provision and restore sender, log and inbox consistently.
* Standalone: build in server with `dub build --compiler=ldc2`. Supply BUS_DB
  (private writable SQLite file), BUS_TENANT (ASCII alphanumeric), BUS_DOMAIN
  (ASCII alphanumeric plus dot, dash or underscore), and three distinct random
  alphanumeric secrets of at least 32 characters in BUS_PRODUCER, BUS_CONSUMER
  and BUS_ADMIN via trusted process configuration. Run `./neko-event-bus`.
  Default URL is http://127.0.0.1:8097/ and BUS_PORT overrides the port.
  The server binds to loopback. Keep it private. Static role tokens apply to
  the whole instance. There is no remote authentication, TLS or per-group ACL.
  Rotate tokens by restarting. Never expose this listener directly to a network.

## HTTP contract

Use Authorization Bearer and JSON bodies. Topics contain two or more slash-separated
plain segments. Groups use one segment. Subscribe before publishing. New groups
start at the earliest available payload (first), initially zero. Offsets refer to the next event.

| Role | Operation | Fields |
| --- | --- | --- |
| Admin | POST /v1/subscribe | topic, group |
| Producer | POST /v1/publish | topic, id, payload (string) |
| Consumer | POST /v1/peek | topic, group |
| Consumer | POST /v1/settle | topic, group, offset, attempt, accepted (boolean) |
| Admin | GET /v1/status | none |
| Admin | POST /v1/retry | topic, group, offset |

An empty object from peek means no backlog. Process idempotently and return the
current offset and attempt. A negative settlement increments the attempt.
Timeouts leave the head unchanged. Three negative settlements quarantine the
head in place until an administrator releases it. Later events stay behind it.
The Tabler/htmx console at / shows offsets and lag and can release quarantined
heads. Assets are embedded from database/desktop/vendor. No CDN is required.

Event IDs are unique per topic. Reuse with changed content is rejected.
The entire snapshot is limited to 8 MiB. By default acknowledged events remain for replay
and deduplication. No horizontal coordination, lease, remote
broker forwarding or exactly-once delivery. Monitor growth and plan an offline
migration before filling the log. Treat backups and files as sensitive.

## Checks

Run `dub test --compiler=ldc2` here and in bridge. The latter expects sibling
neko-integration-foundation and neko-edge-foundation checkouts beside neko-services.
After building server, run `python3 tests/smoke.py` here. Set BROWSER_TEST=1 and
CHROMIUM to a Chrome executable for the offline UI check. Cache DUB dependencies
before disconnecting. The workflow pins the tested sibling commits.

## Storage and retention

Choose exactly one store. SQLite is the default and requires BUS_DB.
For PostgreSQL set BUS_STORAGE=postgres and BUS_POSTGRES_URL, leave BUS_DB
unset and install libpq. Use a dedicated database and a direct session with
a dedicated role. For a remote server provision the CA and use sslmode=verify-full.
The shared blob adapter creates hdb_blobs and claims a database-wide writer lock.
The Event Bus disables connection reset so a writer cannot resume with an old
snapshot after session loss. Restart it after resolving the outage. This is
single-writer persistence, without leader election or automatic failover.

BUS_RETAIN_ACKED defaults to -1 (keep all). Set a nonnegative count to keep
that many payloads behind the slowest group. On positive settlement, older
payloads in that topic are replaced by receipts containing the ID and SHA-256
digest. A blocked or lagging group pins its unread events. Replay of a retired
ID with identical bytes returns its original offset without republishing.
New groups cannot recover retired content. Back up before enabling this option.
The first compaction upgrades the snapshot to version 2. Old binaries reject
it. A rollback requires restoring a compatible backup. Changing back to -1
stops further pruning. It does not reconstruct discarded data.

Receipts still count toward the 8 MiB limit. For short events they can be
larger than the original. Admission reserves room for that growth. A full
legacy snapshot may defer pruning until migration. This reclaims logical
payload space, without guaranteeing disk shrinkage or erasure of old backups.

## Operations

GET /live checks the process. GET /ready checks the store and snapshot and
returns 503 on failure. GET /metrics requires the admin token and exposes
aggregate group count, lag and quarantine count in Prometheus text format.
These checks do not guarantee remaining write capacity.

Build the binary on Ubuntu 24.04 and run
`docker build -t neko-event-bus -f server/Containerfile server` from this
directory. Prepare the image before disconnecting. Use a private volume writable
by UID 10001 at /data, set BUS_DB=/data/events.db for SQLite, and inject the
role tokens and scope at runtime. The listener remains on loopback. A client
must share its network namespace. The isolated smoke test in tests/container.sh
uses temporary storage and no network. Use a persistent volume for real data.

## External brokers

See [optional outbound adapters](exporters/README.md) for NATS JetStream, MQTT 5, Kafka and RabbitMQ. Export is disabled by default.

## Security integration

See [security profiles](security/README.md) for scoped publishing, time-limited exports, audit records and client certificate rotation.
