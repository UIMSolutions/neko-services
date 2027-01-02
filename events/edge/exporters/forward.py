"""One explicit, scope-bound outbound attempt. No background retries."""
import asyncio
import hashlib
import http.client
import json
import logging
from pathlib import Path
import os
import re
import ssl
import sys
import signal
import threading
from dataclasses import dataclass

TIMEOUT = 10
FIELDS = ("tenant", "domain", "topic", "group", "broker", "destination")


@dataclass(frozen=True)
class Endpoint:
    host: str
    port: int
    ca: str
    cert: str
    key: str
    local_test: bool = False

    def __post_init__(self):
        if not re.fullmatch(r"[a-zA-Z0-9.-]+", self.host) or not 1 <= self.port <= 65535:
            raise ValueError("Invalid host or port")
        if self.local_test:
            if self.host != "127.0.0.1":
                raise ValueError("Loopback only")
        elif not all((self.ca, self.cert, self.key)):
            raise ValueError("Missing TLS settings")

    def tls(self):
        if self.local_test:
            return None
        context = ssl.create_default_context(cafile=self.ca)
        context.load_cert_chain(self.cert, self.key)
        return context


class Source:
    def __init__(self, port, token):
        self.port = port
        self.token = token

    def request(self, action, body):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=TIMEOUT)
        try:
            conn.request("POST", "/v1/export/" + action, json.dumps(body, ensure_ascii=False).encode(),
                         {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            response = conn.getresponse()
            if response.status != 200:
                raise RuntimeError("Source rejected request")
            return json.loads(response.read(4 * 1024 * 1024))
        finally:
            conn.close()


async def jetstream(endpoint, dest, key, data):
    import nats
    scheme = "nats" if endpoint.local_test else "tls"
    nc = await nats.connect(f"{scheme}://{endpoint.host}:{endpoint.port}", tls=endpoint.tls(),
                            allow_reconnect=False, connect_timeout=TIMEOUT)
    try:
        ack = await nc.jetstream().publish(dest, data, headers={"Nats-Msg-Id": key},
                                           timeout=TIMEOUT)
        return bool(ack.stream and ack.seq > 0)
    finally:
        await nc.close()


def mqtt(endpoint, dest, key, data):
    import paho.mqtt.client as paho
    client = paho.Client(paho.CallbackAPIVersion.VERSION2, protocol=paho.MQTTv5,
                         reconnect_on_failure=False)
    if not endpoint.local_test:
        client.tls_set_context(endpoint.tls())
    received = {}
    ready = threading.Event()

    def on_publish(client, userdata, mid, reason_code, properties):
        received[mid] = reason_code.value
        ready.set()

    client.on_publish = on_publish
    client.connect_timeout = TIMEOUT
    client.connect(endpoint.host, endpoint.port)
    client.loop_start()
    try:
        result = client.publish(dest, data, qos=1, retain=False)
        return (result.rc == paho.MQTT_ERR_SUCCESS and ready.wait(TIMEOUT)
                and received.get(result.mid) == 0)
    finally:
        client.disconnect()
        client.loop_stop()


def kafka(endpoint, dest, key, data):
    from confluent_kafka import Producer
    config = {"bootstrap.servers": f"{endpoint.host}:{endpoint.port}",
              "enable.idempotence": True, "acks": "all", "message.timeout.ms": TIMEOUT * 1000}
    if not endpoint.local_test:
        config.update({"security.protocol": "ssl", "ssl.ca.location": endpoint.ca,
                       "ssl.certificate.location": endpoint.cert, "ssl.key.location": endpoint.key,
                       "ssl.endpoint.identification.algorithm": "https"})
    producer = Producer(config)
    result = []

    def report(error, message):
        result.append(error is None and message.topic() == dest and message.offset() >= 0)

    producer.produce(dest, value=data, key=key, on_delivery=report)
    return producer.flush(TIMEOUT + 1) == 0 and result == [True]


def amqp(endpoint, dest, key, data):
    import pika
    options = {}
    if not endpoint.local_test:
        options["ssl_options"] = pika.SSLOptions(endpoint.tls(), endpoint.host)
        options["credentials"] = pika.credentials.ExternalCredentials()
    connection = pika.BlockingConnection(pika.ConnectionParameters(
        endpoint.host, endpoint.port, socket_timeout=TIMEOUT,
        blocked_connection_timeout=TIMEOUT, **options))
    try:
        channel = connection.channel()
        channel.confirm_delivery()
        channel.basic_publish(exchange="", routing_key=dest, body=data, mandatory=True,
                              properties=pika.BasicProperties(message_id=key, delivery_mode=2,
                                                              content_type="application/json"))
        return True
    finally:
        connection.close()


def dispatch(endpoint, broker, dest, key, data):
    if broker == "nats":
        return asyncio.run(jetstream(endpoint, dest, key, data))
    return {"mqtt": mqtt, "kafka": kafka, "amqp": amqp}[broker](endpoint, dest, key, data)


def forward(source, route, endpoint, send=dispatch):
    if set(route) != set(FIELDS) or not all(isinstance(v, str) and v for v in route.values()):
        raise ValueError("Invalid route")
    dest = route["destination"]
    if not re.fullmatch(r"[A-Za-z0-9_-]+(?:[./][A-Za-z0-9_-]+)*", dest) or len(dest) > 200:
        raise ValueError("Expected a concrete destination")
    event = source.request("peek", route)
    if not event:
        return "empty"
    if event["dead"]:
        return "blocked"
    envelope = {name: route[name] for name in ("tenant", "domain", "topic")}
    envelope.update({name: event[name] for name in ("id", "offset", "payload")})
    data = json.dumps(envelope, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()
    key = hashlib.sha256(data).hexdigest()
    if send(endpoint, route["broker"], dest, key, data) is not True:
        return "uncertain"
    source.request("confirm", {**route, **event})
    return "confirmed"


def configured_endpoint(env):
    # Resolve the current generation once. Never mix a new key with an old leaf.
    if "BROKER_IDENTITY_DIR" in env:
        if not env["BROKER_IDENTITY_DIR"] or any(k in env for k in ("BROKER_CA", "BROKER_CERT", "BROKER_KEY")):
            raise ValueError("Ambiguous broker identity")
        generation = Path(env["BROKER_IDENTITY_DIR"]).resolve(strict=True)
        files = [generation / name for name in ("ca.pem", "cert.pem", "key.pem")]
        if not all(p.is_file() and not p.is_symlink() for p in files):
            raise ValueError("Incomplete identity generation")
        return Endpoint(env["BROKER_HOST"], int(env["BROKER_PORT"]), *map(str, files))
    return Endpoint(env["BROKER_HOST"], int(env["BROKER_PORT"]), env["BROKER_CA"],
                    env["BROKER_CERT"], env["BROKER_KEY"])


def main():
    logging.disable(logging.CRITICAL)
    env = os.environ
    source = Source(int(env.get("BUS_PORT", "8097")), env["EXPORT_TOKEN"])
    endpoint = configured_endpoint(env)
    return forward(source, json.loads(env["EXPORT_ROUTE"]), endpoint)


if __name__ == "__main__":
    signal.alarm(45)  # Bound SDK connection and shutdown waits on Linux.
    try:
        outcome = main()
    except Exception:
        outcome = "uncertain"
    print(outcome)
    sys.exit(0 if outcome in ("empty", "confirmed") else 1)
