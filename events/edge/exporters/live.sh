#!/usr/bin/env bash
set -euo pipefail
export LIVE_BROKER=1
# Disposable, local-only test brokers. No production credentials.
case "$1" in
  nats)
    id=$(docker run -d -p 127.0.0.1:4222:4222 nats:2.10-alpine -js)
    ;;
  mqtt)
    printf 'listener 1883\nallow_anonymous true\n' > "$RUNNER_TEMP/mosquitto.conf"
    id=$(docker run -d -p 127.0.0.1:1883:1883 -v "$RUNNER_TEMP/mosquitto.conf:/mosquitto/config/mosquitto.conf:ro" eclipse-mosquitto:2.0)
    ;;
  kafka)
    id=$(docker run -d -p 127.0.0.1:9092:9092 apache/kafka:3.9.1)
    ;;
  amqp)
    id=$(docker run -d -p 127.0.0.1:5672:5672 rabbitmq:4-alpine)
    ;;
  *) exit 2 ;;
esac
trap 'docker rm -f "$id" >/dev/null' EXIT
for i in {1..90}; do
  if docker logs "$id" 2>&1 | grep -E 'Server is ready|mosquitto version .* running|Kafka Server started|Server startup complete' >/dev/null; then
    sleep 2
    timeout 100 python exporters/check.py "$1"
    exit 0
  fi
  sleep 1
done
docker logs "$id" | tail -30
exit 1
