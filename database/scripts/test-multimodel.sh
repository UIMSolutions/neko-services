#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base=source/neko/services/database
mapfile -t modules < <(find "$base"/{domain,application,ports,persistence}/geo "$base"/domain/documents -name '*.d' | sort)
"${DC:-ldc2}" -Isource -unittest -main -of="$tmp/tests" "${modules[@]}" \
  "$base"/domain/services/{graph,metrics,timeseries}.d "$base"/persistence/keyvalue.d \
  "$base"/domain/types/vector.d "$base"/composition/models.d \
  "$base"/ports/storages/blobs.d "$base"/persistence/storages/blobs/{scoped,memory,file}.d \
  "$base"/persistence/repositories/model_checkpoint.d tests/architecture.d
"$tmp/tests"
