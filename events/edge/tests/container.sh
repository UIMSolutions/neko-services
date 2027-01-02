#!/usr/bin/env bash
set -euo pipefail
docker build -t neko-event-test -f server/Containerfile server
export BUS_PRODUCER BUS_CONSUMER BUS_ADMIN
BUS_PRODUCER=$(openssl rand -hex 32)
BUS_CONSUMER=$(openssl rand -hex 32)
BUS_ADMIN=$(openssl rand -hex 32)
id=$(docker run --network none --read-only --cap-drop ALL --security-opt no-new-privileges \
  --tmpfs /data:rw,uid=10001,gid=10001,mode=0700 \
  -e BUS_PRODUCER -e BUS_CONSUMER -e BUS_ADMIN -e BUS_TENANT=test \
  -e BUS_DOMAIN=local -e BUS_DB=/data/events.db -d neko-event-test)
trap 'docker rm -f "$id" >/dev/null' EXIT
for i in {1..30}; do
  if docker exec "$id" curl -fsS --max-time 2 http://127.0.0.1:8097/ready; then exit 0; fi
  sleep 1
done
docker logs "$id"
exit 1
