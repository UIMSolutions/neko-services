# Neko Event Bus – bounded edge profile

Use this profile for small disconnected installations. The existing Event Mesh
backend remains responsible for wildcard routing, webhooks, OData and UI5.
The SQLite log here uses exact topics, one ordered partition per topic, one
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
start at offset zero. Offsets refer to the next event.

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
The entire snapshot is limited to 8 MiB. Acknowledged events remain for replay
and deduplication. No automatic pruning, horizontal coordination, lease, remote
broker forwarding or exactly-once delivery. Monitor growth and plan an offline
migration before filling the log. Treat backups and files as sensitive.

## Checks

Run `dub test --compiler=ldc2` here and in bridge. The latter expects sibling
neko-integration-foundation and neko-edge-foundation checkouts beside neko-services.
After building server, run `python3 tests/smoke.py` here. Set BROWSER_TEST=1 and
CHROMIUM to a Chrome executable for the offline UI check. Cache DUB dependencies
before disconnecting. The workflow pins the tested sibling commits.
