#!/usr/bin/env bash
# End-to-end check of the command line client against a running server or service.
# Usage: HDB_SERVER=http://127.0.0.1:8080 ADMIN_PASSWORD=... SYSTEM_ADMIN_PASSWORD=... tests/cli.sh [before|after]
# before: creates the tenants cli-a and cli-b with data, backup, import and export; after (also following a restart of
# the server): checks the data and removes both tenants. Without an argument: both, one after the other.
set -euo pipefail
cli=${HDB_CLI:-$(dirname "$0")/../build/neko-database-cli}
part=${1:-all}
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
root() { HDB_PASSWORD=${SYSTEM_ADMIN_PASSWORD:?} "$cli" -u "${SYSTEM_ADMIN_USER:-sysadmin}" -t system "$@"; }
a() { HDB_PASSWORD=correct-horse-aaa1 "$cli" -u boss -t cli-a "$@"; }
b() { HDB_PASSWORD=correct-horse-bbb1 "$cli" -u boss -t cli-b "$@"; }
has() { grep -q -- "$1" <<<"$2" || fail "$3: $2"; }
hasnot() { ! grep -q -- "$1" <<<"$2" || fail "$3: $2"; }
refused() { local what=$1; shift; if "$@" >"$dir/out" 2>&1; then fail "$what was accepted: $(cat "$dir/out")"; fi; }

if [ "$part" != after ]; then
  has "Status: UP" "$("$cli" health)" health
  has '"status": "UP"' "$("$cli" health live --json)" "health live"
  HDB_NEW_PASSWORD=correct-horse-aaa1 root tenants create cli-a --admin boss --label "Tenant A" >/dev/null
  HDB_NEW_PASSWORD=correct-horse-bbb1 root tenants create cli-b --admin boss >/dev/null
  has "cli-a" "$(root tenants --json)" "tenant list"

  a sql -c "CREATE TABLE orders (id INTEGER, customer VARCHAR, total DECIMAL)" \
    -c "INSERT INTO orders VALUES (1, 'Zoë, \"Ltd\"', 12.5)" -c "INSERT INTO orders VALUES (2, NULL, 7)" >/dev/null
  has "Zoë" "$(a sql --json -c 'SELECT * FROM orders ORDER BY id')" "select"
  has "orders" "$(a tables)" tables

  # Tenant isolation: the same names, nothing shared
  hasnot orders "$(b tables)" "isolation of tables"
  refused "table of another tenant" b sql -c "SELECT * FROM orders"
  refused "user of another tenant" env HDB_PASSWORD=correct-horse-aaa1 "$cli" -u boss -t cli-b tables
  refused "tenant list without the right" a tenants list

  # Export in all formats, import into the other tenant
  for f in json yaml csv; do
    a export orders -o "$dir/orders.$f" 2>/dev/null
    b import "$dir/orders.$f" --dry-run >/dev/null 2>&1
    hasnot orders "$(b tables)" "dry run of $f"
    b import "$dir/orders.$f" >/dev/null
    b export orders -o "$dir/back.$f" 2>/dev/null
    cmp "$dir/orders.$f" "$dir/back.$f" || fail "round trip of $f"
    has "Zoë" "$(b sql --json -c 'SELECT customer FROM orders WHERE id = 1')" "import of $f"
    has '2' "$(b sql --csv -c 'SELECT COUNT(*) FROM orders')" "rows from $f"
    b sql -c "DROP TABLE orders" >/dev/null
  done
  refused "broken file" a import /dev/stdin --format json <<<'{"tables": 5'
  refused "unknown format" a export orders --format xml
  refused "replacing without --yes" a import "$dir/orders.json" --mode replace

  # Backup and restore
  name=$(a backup create --label first --json | sed -n 's/.*"name": "\(.*\)".*/\1/p')
  [ -n "$name" ] || fail "backup without a name"
  a sql -c "DELETE FROM orders" >/dev/null
  refused "restore without --yes" a restore "$name"
  a restore "$name" --yes >/dev/null
  has 2 "$(a sql --csv -c 'SELECT COUNT(*) FROM orders')" restore
  a backup download "$name" -o "$dir/copy.bak" 2>/dev/null
  hasnot "$name" "$(b backup)" "isolation of backups"
  refused "restore of another tenant's backup" b restore "$name" --yes
  a backup delete "$name" --yes >/dev/null
  has uploaded "$(a backup upload "$dir/copy.bak")" upload

  HDB_NEW_PASSWORD=correct-horse-vera a users create vera --role viewer >/dev/null
  refused "insert by a viewer" env HDB_PASSWORD=correct-horse-vera "$cli" -u vera -t cli-a sql -c "INSERT INTO orders VALUES (9,'x',1)"
  token=$(a login)
  has cli-a "$(HDB_TOKEN=$token "$cli" whoami)" "session token"
  HDB_TOKEN=$token "$cli" logout
  refused "ended session" env HDB_TOKEN="$token" "$cli" whoami
  a sql -c "INSERT INTO orders VALUES (3, 'after the checkpoint', 1)" >/dev/null
fi
if [ "$part" != before ]; then
  has 3 "$(a sql --csv -c 'SELECT COUNT(*) FROM orders')" "data kept"
  has vera "$(a users)" "users kept"
  has uploaded "$(a backup)" "backups kept"
  root tenants disable cli-a >/dev/null
  refused "login to a disabled tenant" a tables
  refused "deleting without --yes" root tenants delete cli-a
  root tenants delete cli-a --yes >/dev/null
  refused "deleting an active tenant" root tenants delete cli-b --yes
  root tenants disable cli-b >/dev/null
  root tenants delete cli-b --yes >/dev/null
  hasnot cli-a "$(root tenants)" "tenant deletion"
fi
echo "cli test passed ($part)"
