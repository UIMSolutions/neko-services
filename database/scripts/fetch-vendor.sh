#!/usr/bin/env bash
# Fetches Tabler, Tabler Icons and htmx from npm into public/vendor/. The program contains these files and needs no CDN.
# The files are part of the repository: run this only to change a version.
set -euo pipefail
cd "$(dirname "$0")/.."
TABLER=1.7.5 ICONS=3.52.0 HTMX=2.0.11
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
target="$PWD/public/vendor"
mkdir -p "$target/fonts"
(
  cd "$tmp"
  npm pack --silent "@tabler/core@$TABLER" "@tabler/icons-webfont@$ICONS" "htmx.org@$HTMX" >/dev/null
  for f in *.tgz; do mkdir "${f%.tgz}" && tar xzf "$f" -C "${f%.tgz}"; done
)
core="$tmp/tabler-core-$TABLER/package" icons="$tmp/tabler-icons-webfont-$ICONS/package" htmx="$tmp/htmx.org-$HTMX/package"
cp "$core/dist/css/tabler.min.css" "$core/dist/js/tabler.min.js" "$htmx/dist/htmx.min.js" "$target/"
cp "$icons/dist/fonts/tabler-icons.woff2" "$target/fonts/"
# one font instead of forty parts
python3 - "$icons/dist/tabler-icons.min.css" "$target/tabler-icons.min.css" <<'PY'
import re, sys
css = re.sub(r"@font-face\{[^}]*\}", "", open(sys.argv[1]).read())
face = '@font-face{font-family:"tabler-icons";font-style:normal;font-weight:400;src:url("fonts/tabler-icons.woff2") format("woff2")}'
open(sys.argv[2], "w").write(css.replace("*/", "*/" + face, 1))
PY
cp "$icons/LICENSE" "$target/LICENSE-tabler.txt"
cp "$htmx/LICENSE" "$target/LICENSE-htmx.txt"
chmod 644 "$target"/*.* "$target"/fonts/*
sed -i '/^\/\/# sourceMappingURL/d' "$target/tabler.min.js"
sed -i 's|/\*# sourceMappingURL=[^*]*\*/||' "$target/tabler.min.css"
echo "Tabler $TABLER, Tabler Icons $ICONS, htmx $HTMX"
