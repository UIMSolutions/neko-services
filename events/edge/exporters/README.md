# Optional outbound broker clients

The D server and embedded log stay independent of Python and external brokers.
Run one trusted Linux Python 3.12 process beside the loopback HTTP service for
one explicit export attempt. This is an outbound adapter for an ordinary
EventBus subscription. Never attach it to the private KeyEventBridge group.
The broker's response cannot prove downstream business processing.

## Provisioning

1. Create a dedicated group per destination using the admin subscription API.
   Do not reuse a group's cursor when changing brokers. A new group starts at
   the earliest retained payload. Use a dedicated source instance per tenant
   and security domain.
2. Set BUS_EXPORT_ROUTES on the server to a JSON array. Each object contains
   the following six fields plus a unique token field. Generate a distinct
   random alphanumeric secret of at least 32 characters per route. Deliver
   configuration through a trusted secret manager. Missing configuration
   disables export. Existing consumer credentials cannot read or settle a
   reserved group while it remains configured.
3. Set EXPORT_ROUTE to the same six fields without the token. Set EXPORT_TOKEN
   separately in the worker. Use BUS_PORT if different from 8097. Keep server
   secrets out of the worker environment.

```json
{"tenant":"Alpha","domain":"local","topic":"stock/change","group":"export1","broker":"nats","destination":"stock.change"}
```

4. Set BROKER_HOST (DNS name or IPv4), BROKER_PORT, BROKER_CA, BROKER_CERT
   and BROKER_KEY. The last three are local PEM paths. Provision the private
   key for noninteractive use with restricted file permissions. Bind broker
   ACLs and the client certificate to the approved destination and domain.
   Only the trusted deployment selects the remote host. The server validates
   route fields, not remote identity. Isolate the local HTTP hop in a private
   network namespace. The executable requires mutual TLS. Only the test
   harness uses plaintext on loopback.
5. Pre-stage a reviewed wheelhouse for the selected client and dependencies.
   Install with pip --no-index --find-links using the relevant pin from
   requirements.txt. Run `python3 forward.py` from this directory. The process
   handles at most one event. The Linux watchdog terminates it after 45 seconds.

| broker | Provision beforehand | Required confirmation |
| --- | --- | --- |
| nats | JetStream stream for the concrete subject | Stream and positive sequence |
| mqtt | MQTT 5 topic and active subscription | QoS 1 PUBACK with reason 0 |
| kafka | Topic and certificate ACL | Delivery report with offset, acks=all |
| amqp | RabbitMQ queue in default vhost, EXTERNAL authentication | Mandatory routing and publisher confirm via default exchange |

Payloads are UTF-8 JSON with tenant, domain, topic, id, offset and payload.
The payload field is the original string. Deduplicate using source installation,
scope, topic and id. Preserve installation identity across restarts. A lost
confirmation can result in duplicate publication. Only an authenticated worker
may submit the exact current event and attempt. The server trusts that worker's
report. Restrict its credentials accordingly.

Exit zero means confirmed or empty. Blocked, uncertain and timeout outcomes
require inspection before retry. No automatic application retry, inbound
consumer, distributed transaction or cross-domain transfer is provided.
The broker integration workflow uses temporary local brokers and reads
each publication independently. Production PKI and ACLs require deployment tests.
