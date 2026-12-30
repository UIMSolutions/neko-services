"""Read-only Maildir++ folder totals for a trusted, local, stable directory."""
import argparse
import json
import os
from pathlib import Path
import re
import time


def count(folder):
    if folder.is_symlink() or not folder.is_dir():
        raise ValueError("Expected a local directory")
    total = 0
    for part in ("cur", "new"):
        path = folder / part
        if path.is_symlink() or not path.is_dir():
            raise ValueError("Incomplete Maildir")
        with os.scandir(path) as entries:
            total += sum(1 for entry in entries if not entry.name.startswith(".")
                         and entry.is_file(follow_symlinks=False))
    return total


def snapshot(root, instance, owner):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,62}", instance) or not owner or len(owner.encode()) > 128:
        raise ValueError("Invalid instance or account")
    data = dict(version=1, instance=instance, owner=owner, captured=int(time.time()),
                inbox=count(root))
    for key, name in (("sent", ".Sent"), ("drafts", ".Drafts"), ("trash", ".Trash")):
        path = root / name
        try:
            path.lstat()
        except FileNotFoundError:
            continue
        data[key] = count(path)
    return data


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("instance")
    parser.add_argument("owner")
    args = parser.parse_args()
    try:
        print(json.dumps(snapshot(args.root, args.instance, args.owner), ensure_ascii=False))
    except (ValueError, OSError):
        parser.error("Cannot export folder counts")
