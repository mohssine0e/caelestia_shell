#!/usr/bin/env python3
"""Resolve the current location through GeoClue2 over the system D-Bus.

Uses hardware-backed positioning (GPS/WiFi/cell) and rejects coarse IP-based
results: results whose accuracy is worse than --max-accuracy (default 2000 m)
are reported as unavailable instead of being used.

Modes:
  --once   Print one JSON object and exit (default).
  --watch  Keep the GeoClue client open and print one JSON line whenever the
           location changes (plus {"error": ...} lines for coarse/unavailable
           results). Runs until terminated.

This is optional: selecting a city in the Prayer settings always works offline.
"""

from __future__ import annotations

import argparse
import json
import signal
import sys
import time

DEST = "org.freedesktop.GeoClue2"
MANAGER_PATH = "/org/freedesktop/GeoClue2/Manager"
MANAGER_IFACE = "org.freedesktop.GeoClue2.Manager"
CLIENT_IFACE = "org.freedesktop.GeoClue2.Client"
LOCATION_IFACE = "org.freedesktop.GeoClue2.Location"
PROPS_IFACE = "org.freedesktop.DBus.Properties"


def _call(conn, dest, path, iface, method, params, timeout_ms=5000):
    from gi.repository import Gio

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


def _open_client(conn, accuracy_level: int) -> str:
    from gi.repository import GLib

    reply = _call(conn, DEST, MANAGER_PATH, MANAGER_IFACE, "GetClient", None, timeout_ms=5000)
    client_path = reply.unpack()[0]
    if not client_path or client_path == "/":
        raise RuntimeError("location service returned no client")

    _set_prop(conn, DEST, client_path, CLIENT_IFACE, "DesktopId", GLib.Variant("s", "caelestia-shell"))
    _set_prop(conn, DEST, client_path, CLIENT_IFACE, "RequestedAccuracyLevel", GLib.Variant("u", accuracy_level))
    _call(conn, DEST, client_path, CLIENT_IFACE, "Start", None, timeout_ms=5000)
    return client_path


def _close_client(conn, client_path: str) -> None:
    from gi.repository import GLib

    try:
        _call(conn, DEST, client_path, CLIENT_IFACE, "Stop", None, timeout_ms=2000)
    except Exception:
        pass
    try:
        _call(conn, DEST, MANAGER_PATH, MANAGER_IFACE, "DeleteClient", GLib.Variant("(o)", (client_path,)), timeout_ms=2000)
    except Exception:
        pass


def _read_location(conn, client_path: str) -> dict | None:
    location_path = _get_prop(conn, DEST, client_path, CLIENT_IFACE, "Location")
    if not location_path or location_path == "/":
        return None
    lat = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Latitude"))
    lon = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Longitude"))
    try:
        accuracy = float(_get_prop(conn, DEST, location_path, LOCATION_IFACE, "Accuracy"))
    except Exception:
        accuracy = None
    return {"latitude": lat, "longitude": lon, "accuracy": accuracy}


def _connect():
    import gi

    gi.require_version("Gio", "2.0")
    from gi.repository import Gio

    conn = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
    if conn is None:
        raise RuntimeError("cannot connect to the system bus")
    return conn


def locate_once(timeout: float, accuracy_level: int, max_accuracy: float) -> dict:
    conn = _connect()
    client_path = _open_client(conn, accuracy_level)
    try:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            location = _read_location(conn, client_path)
            if location is not None:
                accuracy = location.get("accuracy")
                if accuracy is None or accuracy > max_accuracy:
                    raise RuntimeError(
                        "hardware location unavailable"
                        + (f" (coarse accuracy {int(accuracy)} m)" if accuracy is not None else "")
                    )
                return location
            time.sleep(0.25)
        raise RuntimeError("location service timed out")
    finally:
        _close_client(conn, client_path)


def watch(accuracy_level: int, max_accuracy: float, initial_timeout: float) -> int:
    from gi.repository import GLib

    conn = _connect()
    client_path = _open_client(conn, accuracy_level)

    loop = GLib.MainLoop()
    state = {
        "last_key": None,
        "last_error": None,
        "started": time.monotonic(),
        "timed_out": False,
    }

    def emit(payload: dict) -> None:
        print(json.dumps(payload), flush=True)

    def stop(*_args) -> None:
        if loop.is_running():
            loop.quit()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    def poll() -> bool:
        try:
            location = _read_location(conn, client_path)
        except Exception as exc:
            emit({"error": "location_unavailable", "message": str(exc)})
            loop.quit()
            return False

        if location is None:
            if not state["timed_out"] and time.monotonic() - state["started"] >= initial_timeout:
                state["timed_out"] = True
                if state["last_error"] != "timeout":
                    state["last_error"] = "timeout"
                    emit({"error": "location_timeout"})
            return True

        accuracy = location.get("accuracy")
        if accuracy is None or accuracy > max_accuracy:
            key = ("coarse", round(accuracy or -1.0))
            if key != state["last_error"]:
                state["last_error"] = key
                emit({
                    "error": "no_hardware_location",
                    "accuracy": accuracy,
                })
            return True

        key = (round(location["latitude"], 6), round(location["longitude"], 6), round(accuracy or 0.0, 1))
        if key != state["last_key"]:
            state["last_key"] = key
            state["last_error"] = None
            state["timed_out"] = False
            emit({
                "latitude": location["latitude"],
                "longitude": location["longitude"],
                "accuracy": accuracy,
            })
        return True

    poll()
    source_id = GLib.timeout_add_seconds(1, poll)
    try:
        loop.run()
    finally:
        try:
            GLib.source_remove(source_id)
        except Exception:
            pass
        _close_client(conn, client_path)
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Resolve current location via GeoClue2 hardware sources.")
    parser.add_argument("--once", action="store_true", help="Print one location and exit (default)")
    parser.add_argument("--watch", action="store_true", help="Stream location updates as JSON lines")
    parser.add_argument("--timeout", type=float, default=8.0, help="Timeout for --once / initial --watch wait")
    parser.add_argument("--accuracy", type=int, default=8, help="GeoClue accuracy level (8 = exact)")
    parser.add_argument("--max-accuracy", type=float, default=2000.0, help="Reject results coarser than this many metres")
    args = parser.parse_args(argv)

    try:
        if args.watch:
            return watch(max(1, min(8, args.accuracy)), max(1.0, args.max_accuracy), max(1.0, args.timeout))
        result = locate_once(max(1.0, args.timeout), max(1, min(8, args.accuracy)), max(1.0, args.max_accuracy))
    except Exception as exc:
        message = str(exc) or exc.__class__.__name__
        print(f"location unavailable: {message}", file=sys.stderr)
        return 2
    json.dump(result, sys.stdout)
    sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
