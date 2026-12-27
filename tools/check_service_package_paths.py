#!/usr/bin/env python3
"""Check tracked SDL references to the local neko-services:service package."""
from pathlib import Path
import re
import subprocess
import sys

OLD = {"neko-platform:service", "uim-platform:service"}
LOCAL = "neko-services:service"


def check(root, manifests):
    root = Path(root).resolve()
    errors = []
    base = (root / "dub.sdl").read_text(encoding="utf-8")
    if not re.search(r'(?m)^\s*name\s+"neko-services"\s*$', base):
        errors.append("Missing neko-services base package")
    registered = re.findall(r'(?m)^\s*subPackage\s+"([^"]+)"\s*$', base)
    if not any((root / p).resolve() == root / "service" for p in registered):
        errors.append("Missing local service subpackage registration")
    service = root / "service" / "dub.sdl"
    if not service.is_file() or not re.search(r'(?m)^\s*name\s+"service"\s*$', service.read_text(encoding="utf-8")):
        errors.append("Missing service subpackage manifest")

    for relative in manifests:
        file = root / relative
        for line in file.read_text(encoding="utf-8").splitlines():
            match = re.match(r'\s*dependency\s+"([^"]+)"(.*)', line)
            if not match:
                continue
            name, attrs = match.groups()
            if name in OLD:
                errors.append(f"{relative}: obsolete dependency {name}")
                continue
            if name == ":service" and file != root / "dub.sdl":
                errors.append(f"{relative}: :service is only valid in the base package")
                continue
            if name not in {LOCAL, ":service"}:
                continue
            path = re.search(r'\bpath\s*=\s*"([^"]+)"', attrs)
            if not path or (file.parent / path.group(1)).resolve() != root:
                errors.append(f"{relative}: {name} must point to the neko-services base package")
    return errors


def main():
    root = Path(__file__).resolve().parents[1]
    result = subprocess.check_output(["git", "ls-files", "-z"], cwd=root)
    manifests = sorted(Path(p) for p in result.decode().split("\0") if p and Path(p).name == "dub.sdl")
    errors = check(root, manifests)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    print(f"Validated local service dependencies in {len(manifests)} tracked SDL manifests")
    return 0


if __name__ == "__main__":
    sys.exit(main())
