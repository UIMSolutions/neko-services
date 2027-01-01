#!/bin/sh
# Puts Tabler, htmx and the icons into public/. Run it to change a version and commit the
# result: builds and the running service need no network.
set -eu
TABLER=${TABLER:-1.8.6}
HTMX=${HTMX:-2.0.11}
ICONS=${ICONS:-3.65.0}
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fetch() { # package dir
  mkdir -p "$tmp/$2" "public/vendor/$2"
  npm pack "$1" --silent --pack-destination "$tmp/$2" >/dev/null
  tar -xzf "$tmp/$2"/*.tgz -C "$tmp/$2"
  [ ! -f "$tmp/$2/package/LICENSE" ] || cp "$tmp/$2/package/LICENSE" "public/vendor/$2/"
}
fetch "@tabler/core@$TABLER" tabler
cp "$tmp/tabler/package/dist/css/tabler.min.css" "$tmp/tabler/package/dist/js/tabler.min.js" public/vendor/tabler/
fetch "htmx.org@$HTMX" htmx
cp "$tmp/htmx/package/dist/htmx.min.js" public/vendor/htmx/
fetch "@tabler/icons@$ICONS" icons
# one sprite with the icons that the templates use
{
  echo '<svg xmlns="http://www.w3.org/2000/svg">'
  for icon in $(sort -u scripts/icons.txt); do
    printf '<symbol id="%s" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">' "$icon"
    sed -e '1,/^>/d' -e '/<\/svg>/d' "$tmp/icons/package/icons/outline/$icon.svg" | tr -d '\n'
    echo '</symbol>'
  done
  echo '</svg>'
} > public/vendor/icons/icons.svg
ls -l public/vendor/*
