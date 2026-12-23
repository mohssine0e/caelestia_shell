#!/usr/bin/env python3
"""Back up an unreadable store before any replacement can overwrite it."""

import json
import os
import shutil
import sys
from datetime import datetime, timezone


def backup(path):
    if not os.path.exists(path):
        return {"status": "missing"}
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    backup_path = f"{path}.corrupt.{stamp}"
    suffix = 1
    while os.path.exists(backup_path):
        backup_path = f"{path}.corrupt.{stamp}.{suffix}"
        suffix += 1
    try:
        os.makedirs(os.path.dirname(path), mode=0o700, exist_ok=True)
        shutil.copy2(path, backup_path)
        os.chmod(backup_path, 0o600)
        return {"status": "corrupt", "backup_path": backup_path}
    except Exception as e:
        return {"status": "backup_failed", "error": str(e)}


def main():
    if len(sys.argv) != 2:
        print(json.dumps({"status": "backup_failed", "error": "usage: store_guard.py <path>"}))
        return 2
    print(json.dumps(backup(sys.argv[1])))
    return 0


if __name__ == "__main__":
    sys.exit(main())
