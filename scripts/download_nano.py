#!/usr/bin/env python3
"""Fetch the pinned DE/EN Nano assets; model weights stay outside Git."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile
import urllib.request

ROOT = Path(__file__).resolve().parent.parent


def sha256(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify local files without downloading")
    args = parser.parse_args()
    manifest = json.loads((ROOT / "scripts/nano-model.json").read_text())
    destination = ROOT / "assets/models/nano"
    for name, expected in manifest["files"].items():
        path = destination / name
        if path.is_file() and sha256(path) == expected:
            continue
        if args.check:
            raise SystemExit(f"Missing or changed Nano asset: {name}. Run scripts/download_nano.py.")
        if path.exists():
            raise SystemExit(f"Refusing to overwrite changed Nano asset: {path}. Move it aside first.")
        destination.mkdir(parents=True, exist_ok=True)
        url = f"https://huggingface.co/{manifest['repo_id']}/resolve/{manifest['revision']}/{name}"
        print(f"Downloading {name}", flush=True)
        fd, temp_name = tempfile.mkstemp(dir=destination, prefix=".download-")
        temp = Path(temp_name)
        try:
            with os.fdopen(fd, "wb") as target, urllib.request.urlopen(url, timeout=30) as source:
                while chunk := source.read(1024 * 1024):
                    target.write(chunk)
            if sha256(temp) != expected:
                raise SystemExit(f"SHA-256 mismatch: {name}; download discarded.")
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)
    print("Nano assets verified (DE/EN).")


if __name__ == "__main__":
    main()
