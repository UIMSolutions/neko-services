#!/usr/bin/env bash
# End-to-end smoke test against a running service: ./tests/smoke.sh http://127.0.0.1:8090 admin <password>
set -euo pipefail
B=${1:-http://127.0.0.1:8090}; U=${2:-admin}; P=${3:?password}
TOK=$(curl -sf -H 'Content-Type: application/json' -d "{\"username\":\"$U\",\"password\":\"$P\"}" "$B/api/v1/auth/token" | sed 's/.*"access_token":"\([^"]*\)".*/\1/')
H="Authorization: Bearer $TOK"
curl -sf "$B/health" >/dev/null && echo "health ok"
curl -sf -H "$H" "$B/api/v1/me" >/dev/null && echo "token ok"
test "$(curl -s -o /dev/null -w '%{http_code}' "$B/api/v1/sites")" = 401 && echo "unauthenticated rejected"
echo smoke > /tmp/portal-smoke.txt
ID=$(curl -sf -H "$H" -F file=@/tmp/portal-smoke.txt -F folder=smoke "$B/api/v1/files" | sed 's/.*"id":"\([^"]*\)".*/\1/')
test "$(curl -sf -H "$H" "$B/api/v1/files/$ID/content")" = smoke && echo "file round-trip ok"
curl -sf -X DELETE -H "$H" "$B/api/v1/files/$ID" && echo "file deleted"
