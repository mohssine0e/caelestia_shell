#!/usr/bin/env bash
# Runs the QML tests in tests/qml with Qt's qmltestrunner, offscreen.
# BetterLyrics.qml is copied without "pragma Singleton" so a test can create it, and the real
# Quickshell modules are replaced by the small stubs in tests/qml/stubs.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

# Prefer a Qt6 runner. Arch ships a Qt5 `qmltestrunner` in /usr/bin which
# silently fails on Qt6 modules ("module QtQuick is not installed"), so a bare
# `command -v qmltestrunner` can pick the wrong one.
runner="${QMLTESTRUNNER:-}"
if [ -z "$runner" ]; then
    for candidate in qmltestrunner6 /usr/lib/qt6/bin/qmltestrunner qmltestrunner; do
        path="$(command -v "$candidate" 2>/dev/null || true)"
        if [ -n "$path" ] && "$path" -help >/dev/null 2>&1; then
            case "$(pacman -Qo "$path" 2>/dev/null || true)" in
            *qt5-*) continue ;;   # Qt5 runner cannot load Qt6 modules
            esac
            runner="$path"
            break
        fi
    done
fi
if [ -z "$runner" ]; then
    echo "No Qt6 qmltestrunner found. Install qt6-declarative." >&2
    exit 1
fi

# Generate into a path outside the scanned -input tree, so the runner does not
# pick up the generated files as tests (they are not TestCases).
gen="$root/tests/generated"
rm -rf "$gen"
mkdir -p "$gen/services" "$gen/utils/scripts"
cp "$root/utils/scripts/lyrics.js" "$gen/utils/scripts/lyrics.js"
grep -v '^pragma Singleton' "$root/services/BetterLyrics.qml" > "$gen/services/BetterLyricsUnderTest.qml"
trap 'rm -rf "$gen"' EXIT

# The stubs must win over the installed Quickshell module; -import is searched
# before the default import path, but a real module in QT_INSTALL_QML still
# takes precedence in some runners, so also pin QML_IMPORT_PATH to the stubs.
QT_QPA_PLATFORM=offscreen QML_IMPORT_PATH="$root/tests/qml/stubs" \
    "$runner" -import "$root/tests/qml/stubs" -input "$root/tests/qml" "$@"
