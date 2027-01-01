#!/usr/bin/env bash
# Runs "dub test --config=test" including PostgreSQL and MongoDB. Each database that is installed is
# started as a temporary instance on a local port and removed afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
free_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])'; }
pgport=$(free_port)
mongoport=$(free_port)
pgbin=$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1 || true)
mongo=
cleanup() {
  [ ! -d "$tmp/pg" ] || "$pgbin/pg_ctl" -D "$tmp/pg" -m immediate stop >/dev/null 2>&1 || true
  [ -z "$mongo" ] || { kill "$mongo" 2>/dev/null && wait "$mongo" 2>/dev/null; } || true
  rm -rf "$tmp"
}
trap cleanup EXIT

if [ -n "$pgbin" ]; then
  "$pgbin/initdb" -D "$tmp/pg" -U test --auth=trust -E UTF8 --no-sync >/dev/null
  "$pgbin/pg_ctl" -D "$tmp/pg" -w -l "$tmp/pg.log" \
    -o "-c listen_addresses=127.0.0.1 -p $pgport -k $tmp -c fsync=off" start >/dev/null
  export CUSTOM_DOMAIN_TEST_POSTGRES_URL="postgresql://test@127.0.0.1:$pgport/postgres"
fi
if command -v mongod >/dev/null; then
  mkdir "$tmp/mongo"
  mongod --dbpath "$tmp/mongo" --port "$mongoport" --bind_ip 127.0.0.1 --unixSocketPrefix "$tmp" >"$tmp/mongo.log" 2>&1 &
  mongo=$!
  for _ in $(seq 60); do (exec 3<>"/dev/tcp/127.0.0.1/$mongoport") 2>/dev/null && break; sleep 0.25; done
  kill -0 "$mongo" || { tail -5 "$tmp/mongo.log" >&2; exit 1; }
  export CUSTOM_DOMAIN_TEST_MONGO_URI="mongodb://127.0.0.1:$mongoport"
fi
dub test --config=test "$@"
