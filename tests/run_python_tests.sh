#!/usr/bin/env bash
# Runs the Python tests in tests/ with unittest discovery.
#
# The tests import repo modules as `scripts.*` (for example
# `from scripts import notes_backend`), so the repository root has to be on
# sys.path. Running discovery from tests/ alone fails with
# ModuleNotFoundError: No module named 'scripts'.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

cd "$root/tests"
PYTHONPATH="$root" exec python3 -m unittest discover -s . -p "test_*.py" "$@"
