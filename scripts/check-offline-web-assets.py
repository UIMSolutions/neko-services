#!/usr/bin/env python3
"""Validate complete pinned web assets in a clean checkout."""
import hashlib
from pathlib import Path
root = Path(__file__).resolve().parents[1]
blobs = {
  "tabler.min.css": "2962c77a34f77a16d0d3311b2497d432f7754f3d",
  "tabler.min.js": "a0d05b4d33d58ce3210329c210681ae226767c96",
  "htmx.min.js": "e6b8394acb5cda3281a68b4078775ec348d8eafc",
  "tabler-icons.min.css": "21ad6b382e88e32d60c5de9ac69daa087ec85ab0",
  "tabler-icons.woff2": "66d679b196a117631b8a8287a248e0beac55544c",
  "LICENSE.tabler": "aa69649cde83c2d6517ec2498a9c10f5bb3bf54c",
  "LICENSE.htmx": "d3061a372fda562b5a1d0a85bc56c67fc0d7d3fb",
  "LICENSE.tabler-icons": "3e82379dab3fe93d9ee22251949604ed63ddea39"
}
for base in ["database","directory"]:
    backend = root / base / "backend"
    for name, sha in blobs.items():
        data = (backend / "public" / "vendor" / name).read_bytes()
        assert hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest() == sha, (base, name)
    for template in (backend / "views").rglob("*.dt"):
        body = template.read_text(encoding="utf-8")
        assert not any(cdn in body for cdn in ("cdn.jsdelivr.net/npm/@tabler/", "cdn.jsdelivr.net/npm/htmx.org", "unpkg.com/htmx.org")), template
    assert (backend / "public/vendor/tabler-icons.woff2").read_bytes().startswith(b"wOF2")
print("Offline UI assets verified")
