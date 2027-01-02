"""Launch the real D server and verify each configured broker independently."""
import asyncio
import http.client
import json
import os
import secrets
import socket
import subprocess
import sys
import tempfile
import threading
import time

from forward import Endpoint, Source, forward

broker = sys.argv[1]
ports = dict(nats=4222, kafka=9092, amqp=5672, mqtt=1883)
endpoint = Endpoint("127.0.0.1", ports[broker], "", "", "", local_test=True)
route = dict(tenant="Alpha", domain="local", topic="stock/change", group="export1",
             broker=broker, destination="stock.change")
expired = secrets.token_hex(24)
token, admin, producer, consumer = [secrets.token_hex(24) for _ in range(4)]
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
source = Source(port, token)


def api(path, auth, status=200, **values):
    conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
    try:
        conn.request("POST", "/v1/" + path,
                     json.dumps({**dict(topic=route["topic"], group=route["group"]), **values}),
                     {"Content-Type": "application/json", "Authorization": "Bearer " + auth})
        res = conn.getresponse()
        assert res.status == status, (path, res.status, status)
        res.read()
    finally:
        conn.close()


def reject(action):
    try:
        action()
    except RuntimeError:
        return
    raise AssertionError("Unexpected success")


def verify(payload):
    assert json.loads(payload) == dict(tenant="Alpha", domain="local", topic="stock/change",
                                       id="001", offset=0, payload="Änderung")


def deliver():
    assert forward(source, route, endpoint) == "confirmed"


async def stream(create):
    import nats
    client = await nats.connect("nats://127.0.0.1:4222")
    try:
        js = client.jetstream()
        if create:
            await js.add_stream(name="STOCK", subjects=[route["destination"]])
        else:
            verify((await js.get_msg("STOCK", seq=1)).data)
    finally:
        await client.close()


def brokers():
    dest = route["destination"]
    if broker == "nats":
        asyncio.run(stream(True))
        deliver()
        asyncio.run(stream(False))
    elif broker == "amqp":
        import pika
        client = pika.BlockingConnection(pika.ConnectionParameters("127.0.0.1"))
        channel = client.channel()
        channel.queue_declare(queue=dest, durable=True)
        deliver()
        _, props, data = channel.basic_get(dest, auto_ack=True)
        assert props.delivery_mode == 2
        verify(data)
        client.close()
    elif broker == "mqtt":
        import paho.mqtt.client as paho
        subscriber = paho.Client(paho.CallbackAPIVersion.VERSION2, protocol=paho.MQTTv5)
        ready, done = threading.Event(), threading.Event()
        messages = []

        def receive(client, userdata, msg):
            messages.append(msg.payload)
            done.set()

        subscriber.on_message = receive
        subscriber.on_subscribe = lambda *args: ready.set()
        subscriber.on_connect = lambda *args: subscriber.subscribe(dest, qos=1)
        subscriber.connect("127.0.0.1")
        subscriber.loop_start()
        try:
            assert ready.wait(8)
            deliver()
            assert done.wait(8)
            verify(messages[0])
        finally:
            subscriber.disconnect()
            subscriber.loop_stop()
    elif broker == "kafka":
        from confluent_kafka import Consumer
        from confluent_kafka.admin import AdminClient, NewTopic
        cfg = {"bootstrap.servers": "127.0.0.1:9092"}
        admin_client = AdminClient(cfg)
        admin_client.create_topics([NewTopic(dest, 1, 1)])[dest].result(timeout=30)
        client = Consumer({**cfg, "group.id": "verify", "auto.offset.reset": "earliest"})
        try:
            client.subscribe([dest])
            deliver()
            record = client.poll(30)
            assert record is not None and record.error() is None
            verify(record.value())
        finally:
            client.close()


with tempfile.TemporaryDirectory() as tmp:
    env = dict(os.environ, BUS_PORT=str(port), BUS_DB=tmp + "/events.db",
               BUS_TENANT="Alpha", BUS_DOMAIN="local", BUS_STORAGE="sqlite",
               BUS_REQUIRE_LEASES="1",
               BUS_EXPORT_ROUTES=json.dumps([
                   {**route, "token": token, "validFrom": int(time.time()) - 60,
                    "validUntil": int(time.time()) + 600},
                   {**route, "group": "old", "token": expired, "validFrom": 1, "validUntil": 2}]),
               BUS_ADMIN=admin, BUS_CONSUMER=consumer, BUS_PRODUCER=producer)
    with subprocess.Popen(["./server/neko-event-bus"], env=env) as process:
        try:
            for _ in range(100):
                try:
                    api("subscribe", admin)
                    break
                except ConnectionRefusedError:
                    time.sleep(.05)
            else:
                raise RuntimeError("Server unavailable")
            api("subscribe", admin, group="old")
            reject(lambda: Source(port, expired).request("peek", {**route, "group": "old"}))
            assert forward(source, route, endpoint) == "empty"
            api("publish", producer, id="001", payload="Änderung")
            api("peek", consumer, 403)
            api("export/peek", consumer, 401)
            api("publish", token, 401, id="002", payload="other")
            for field in route:
                reject(lambda: source.request("peek", {**route, field: "invalid"}))
            head = source.request("peek", route)
            reject(lambda: source.request("confirm", {**route, **head, "payload": "mismatch"}))
            assert forward(source, route, endpoint, lambda *args: False) == "uncertain"
            assert source.request("peek", route) == head
            if os.environ.get("LIVE_BROKER"):
                brokers()
            else:
                def fake(endpoint, kind, dest, key, payload):
                    verify(payload)
                    return True
                assert forward(source, route, endpoint, fake) == "confirmed"
            assert source.request("peek", route) == {}
            reject(lambda: source.request("confirm", {**route, **head}))
        finally:
            process.terminate()
            process.wait(timeout=10)
print(broker, "passed")
