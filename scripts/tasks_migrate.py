#!/usr/bin/env python3
"""Move a legacy store file from $HOME into the caelestia data dir.

Usage: tasks_migrate.py <new_path> <legacy_path>

Prints one of: exists | migrated | none. Never overwrites an existing file;
the legacy file is renamed to <legacy>.migrated after a successful copy.
"""

import os
import shutil
import sys


def migrate(new_path: str, legacy_path: str) -> str:
    if os.path.exists(new_path):
        return "exists"
    os.makedirs(os.path.dirname(new_path), mode=0o700, exist_ok=True)
    if not os.path.exists(legacy_path):
        return "none"
    shutil.copy2(legacy_path, new_path)
    try:
        os.chmod(new_path, 0o600)
    except OSError:
        pass
    try:
        os.rename(legacy_path, legacy_path + ".migrated")
    except OSError:
        pass
    return "migrated"


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: tasks_migrate.py <new_path> <legacy_path>", file=sys.stderr)
        return 2
    try:
        print(migrate(sys.argv[1], sys.argv[2]))
    except OSError as exc:
        print(str(exc), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
