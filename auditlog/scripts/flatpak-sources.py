#!/usr/bin/env python3
"""Writes packaging/flatpak/dub-sources.json from dub.selections.json.

Run it after dependencies changed: the Flatpak is built without network access,
so every package needs a fixed URL and checksum.
"""
import hashlib
import json
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import quote

root = Path(__file__).resolve().parent.parent
versions = json.loads((root / "dub.selections.json").read_text())["versions"]
versions = {n: v for n, v in versions.items() if isinstance(v, str)}  # without ../service


def source(item):
    name, version = item
    url = f"https://code.dlang.org/packages/{name}/{quote(version)}.zip"
    # curl, as flatpak-builder uses it too
    archive = subprocess.run(["curl", "-fsSL", "--max-time", "60", url], check=True, capture_output=True).stdout
    digest = hashlib.sha256(archive).hexdigest()
    return {"type": "archive", "archive-type": "zip", "url": url, "sha256": digest, "dest": f"dub/{name}/{version}"}


with ThreadPoolExecutor(6) as pool:
    sources = list(pool.map(source, sorted(versions.items())))
(root / "packaging/flatpak/dub-sources.json").write_text(json.dumps(sources, indent=2) + "\n")
print(len(sources), "packages")
