#!/usr/bin/env python3
"""Resolve the current location through GeoClue2 over the system D-Bus.

Prints JSON: {"latitude": ..., "longitude": ..., "accuracy": ...}
Exits non-zero with a short message on stderr if location is unavailable.
This is optional: manual coordinates always work without GeoClue.
"""

from __future__ import annotations

import argparse
import json
import sys
import time

DEST = "org.freedesktop.GeoClue2"
MANAGER_PATH = "/org/freedesktop/GeoClue2/Manager"
MANAGER_IFACE = "org.freedesktop.GeoClue2.Manager"
CLIENT_IFACE = "org.freedesktop.GeoClue2.Client"
LOCATION_IFACE = "org.freedesktop.GeoClue2.Location"
PROPS_IFACE = "org.freedesktop.DBus.Properties"


def _fail(message: str, code: int = 2) -> int:
    print(message, file=sys.stderr)
    return code


def _call(conn, dest, path, iface, method, params, timeout_ms=5000):
    from gi.repository import Gio, GLib

    return conn.call_sync(
        dest,
        path,
        iface,
        method,
        params,
        None,
        Gio.DBusCallFlags.NONE,
        timeout_ms,
        None,
    )


def _get_prop(conn, dest, path, iface, name):
    from gi.repository import GLib

    result = _call(
        conn,
        dest,
        path,
        PROPS_IFACE,
        "Get",
        GLib.Variant("(ss)", (iface, name)),
        timeout_ms=3000,
    )
    return result.unpack()[0]


def _set_prop(conn, dest, path, iface, name, variant):
    from gi.repository import GLib

    _call(
        conn,
        dest,
        path,
        PROPS_IFACE,
        "Set",
        GLib.Variant("(ssv)", (iface, name, variant)),
        timeout_ms=3000,
    )


def locate(timeout: float) -> dict:
    import gi

    gi.require_version("Gio", "2.0")
    from gi.repository import Gio, GLib

    conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    if conn is None:
        raise RuntimeError("cannot connect to the system bus")

    reply = _call(
        conn,
        DEST,
        MANAGER_PATH,
        MANAGER_IFACE,
        "GetClient",
        None,
        timeout_ms=5000,
    )
    client_path = reply.unpack()[0]
    if not client_path or client_path == "/":
        raise RuntimeError("location service returned no client")

    try:
        _set_prop(conn, DEST, client_path, CLIENT_IFACE, "DesktopId", GLib.Variant("s", "caelestia-shell"))
        # Accuracy level 4 = city, enough for prayer times and avoids exact GPS requests.
        _set_prop(conn, DEST, client_path, CLIENT_IFACE, "RequestedAccuracyLevel", GLib.Variant("u", 4))

        _call(conn, DEST, client_path, CLIENT_IFACE, "Start", None, timeout_ms=5000)

        deadline = time.monotonic() + timeout
        location_path = "/"
        while time.monotonic() < deadline:
            location_path = _get_prop(conn, DEST, client_path, CLIENT_IFACE, "Location")
            if location_path and location_path != "/":
                break
            time.sleep(0.25)

        if not location_path or location_path == "/":
            raise RuntimeError("location service timed out")

        lat = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Latitude"))
        lon = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Longitude"))
        try:
            accuracy = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Accuracy"))
        except Exception:
            accuracy = None
        return {"latitude": lat, "longitude": lon, "accuracy": accuracy}
    finally:
        try:
            _call(conn, DEST, client_path, CLIENT_IFACE, "Stop", None, timeout_ms=2000)
        except Exception:
            pass
        try:
            _call(conn, DEST, MANAGER_PATH, MANAGER_IFACE, "DeleteClient", GLib.Variant("(o)", (client_path,)), timeout_ms=2000)
        except Exception:
            pass


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Resolve current location via GeoClue2.")
    parser.add_argument("--timeout", type=float, default=8.0)
    args = parser.parse_args(argv)
    try:
        result = locate(max(1.0, args.timeout))
    except Exception as exc:
        message = str(exc) or exc.__class__.__name__
        return _fail(f"location unavailable: {message}")
    json.dump(result, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
