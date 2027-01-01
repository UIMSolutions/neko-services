#!/bin/sh
# Puts Tabler and htmx into public/vendor/ so the service serves them itself.
# Commit the result: afterwards builds and runs need no network.
set -eu
TABLER=${TABLER:-1.8.6}
HTMX=${HTMX:-2.0.11}
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fetch() { # package dir
    mkdir -p "$tmp/$2" "public/vendor/$2"
    npm pack "$1" --silent --pack-destination "$tmp/$2" >/dev/null
    tar -xzf "$tmp/$2"/*.tgz -C "$tmp/$2"
    cp "$tmp/$2/package/LICENSE" "public/vendor/$2/" 2>/dev/null || true
}
fetch "@tabler/core@$TABLER" tabler
cp "$tmp/tabler/package/dist/css/tabler.min.css" "$tmp/tabler/package/dist/js/tabler.min.js" public/vendor/tabler/
fetch "htmx.org@$HTMX" htmx
cp "$tmp/htmx/package/dist/htmx.min.js" public/vendor/htmx/
ls -l public/vendor/*
# One sprite with the icons the templates use
ICONS=${ICONS:-3.35.0}
mkdir -p "$tmp/icons"
npm pack "@tabler/icons@$ICONS" --silent --pack-destination "$tmp/icons" >/dev/null
tar -xzf "$tmp/icons"/*.tgz -C "$tmp/icons"
{
    echo '<svg xmlns="http://www.w3.org/2000/svg">'
    for i in layout-dashboard list-details shield-lock eye history clock settings database users building menu-2 help layout-sidebar-right; do
        printf '<symbol id="%s" viewBox="0 0 24 24">' "$i"
        sed -n '/<path/p' "$tmp/icons/package/icons/outline/$i.svg" | tr -d '\n'
        echo '</symbol>'
    done
    echo '</svg>'
} > public/icons.svg
