#!/usr/bin/env bash
# Runs a command with a temporary PostgreSQL and MongoDB on free local ports, and removes both afterwards.
# Usage: tests/databases.sh tests/run.sh
# Sets HDB_TEST_POSTGRES_URL and HDB_TEST_MONGODB_URI. A server that is not installed is left out with a message; the
# tests of its storage are then skipped. Needs initdb and postgres (or PG_BIN), and mongod.
set -euo pipefail
dir=$(mktemp -d)
pids=()
stop() {
  for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done
  wait 2>/dev/null || true
  rm -rf "$dir"
}
trap stop EXIT
port() { python3 -c 'import socket;s=socket.socket();s.bind(("127.0.0.1",0));print(s.getsockname()[1])'; }
up() { for _ in $(seq 100); do (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null && return 0; sleep 0.1; done; echo "$2 did not start" >&2; cat "$dir/$2.log" >&2; exit 1; }

bin=${PG_BIN:-$(ls -d /usr/lib/postgresql/*/bin 2>/dev/null | sort -V | tail -1)}
[ -x "${bin:-}/postgres" ] || bin=$(dirname "$(command -v postgres || echo /nowhere/postgres)")
if [ -x "$bin/postgres" ] && [ -x "$bin/initdb" ]; then
  p=$(port)
  "$bin/initdb" -D "$dir/pg" -U hdb -A trust -E UTF8 --no-sync >"$dir/initdb.log"
  "$bin/postgres" -D "$dir/pg" -p "$p" -c listen_addresses=127.0.0.1 -c unix_socket_directories= >"$dir/postgres.log" 2>&1 &
  pids+=($!)
  up "$p" postgres
  export HDB_TEST_POSTGRES_URL="postgresql://hdb@127.0.0.1:$p/postgres"
else
  echo "PostgreSQL is not installed: its storage tests are skipped" >&2
fi
if command -v mongod >/dev/null; then
  p=$(port)
  mkdir "$dir/mongo"
  mongod --dbpath "$dir/mongo" --port "$p" --bind_ip 127.0.0.1 --nounixsocket >"$dir/mongod.log" 2>&1 &
  pids+=($!)
  up "$p" mongod
  export HDB_TEST_MONGODB_URI="mongodb://127.0.0.1:$p/hdbtest"
else
  echo "mongod is not installed: its storage tests are skipped" >&2
fi
"$@"
