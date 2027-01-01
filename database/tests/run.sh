#!/usr/bin/env bash
# Builds the tests once and runs them in parallel processes. Usage: tests/run.sh [number of processes]
# PostgreSQL and MongoDB are tested if HDB_TEST_POSTGRES_URL and HDB_TEST_MONGODB_URI are set (see tests/databases.sh).
set -uo pipefail
cd "$(dirname "$0")/.."
n=${1:-8}
build=$(HDB_TEST_FILTER=-none- timeout 300 dub test --config=test --compiler="${DC:-dmd}" 2>&1) || { grep -v 'Compiling Diet' <<<"$build"; exit 1; }
program=build/database-test-test
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
pids=()
for i in $(seq "$n"); do
  HDB_TEST_SHARD=$i/$n timeout 120 "$program" >"$out/$i" 2>&1 &
  pids+=($!)
done
failed=0
python3 -B tests/texts.py >"$out/texts" || { failed=1; cat "$out/texts"; } # every text has a translation
for i in "${!pids[@]}"; do
  wait "${pids[$i]}" || { failed=1; echo "part $((i + 1)) failed"; }
done
for i in $(seq "$n"); do grep -aE 'FAILED|slow:|skipped|modules passed|Assert|Exception|Error|^tests/|^source/' "$out/$i"; done
exit "$failed"
