#!/usr/bin/env python3
"""Apply the repo's Rune UI settings to Rune's SQLite state.

Rune stores preferences in `<data>/rune-opencode/opencode.sqlite` (honoring
`RUNE_DATA_HOME` / `XDG_DATA_HOME`) under the `state` table rows
`opencode.global.dat` / `settings.v3` and `opencode.global.dat` /
`sidebar.view`. There is no JSON config file; run this while Rune is closed
after deploying the OpenCode setup.

The database is backed up before the first write. If Rune is running, restart
it afterwards so the window reloads the stored settings.
"""

from __future__ import annotations

import argparse
import json
import os
import pathlib
import sqlite3
import sys
import time

ROW_NAME = "opencode.global.dat"
ROW_KEY = "settings.v3"
SIDEBAR_KEY = "sidebar.view"
SIDEBAR_DEFAULTS = {
    "grouping": "project",
    "ordering": "manual",
    "show": {"recent": True, "subagents": False, "serverLabels": True},
    "collapsed": {},
}


def rune_running() -> bool:
    """True while a Rune window is alive; it rewrites the state on save."""
    proc = pathlib.Path("/proc")
    if not proc.is_dir():
        return False
    for entry in proc.glob("[0-9]*/comm"):
        try:
            if entry.read_text().strip() == "opencode-rune":
                return True
        except OSError:
            continue
    return False


def default_db_path() -> pathlib.Path:
    rune_data = os.environ.get("RUNE_DATA_HOME")
    if not rune_data:
        base = os.environ.get("XDG_DATA_HOME") or pathlib.Path.home() / ".local" / "share"
        rune_data = pathlib.Path(base) / "rune-opencode"
    return pathlib.Path(rune_data) / "opencode.sqlite"


def merge(target: dict, updates: dict) -> list[str]:
    """Apply updates in place; return the dotted keys that changed."""
    changed: list[str] = []
    for key, value in updates.items():
        if isinstance(value, dict):
            if not isinstance(target.get(key), dict):
                target[key] = {}
            changed += [f"{key}.{sub}" for sub in merge(target[key], value)]
        elif target.get(key) != value:
            target[key] = value
            changed.append(key)
    return changed


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--db",
        type=pathlib.Path,
        default=default_db_path(),
    )
    parser.add_argument(
        "--settings",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent / "rune-settings.json",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="write even when a Rune window is running (for tests)",
    )
    args = parser.parse_args()

    if not args.db.is_file():
        print(f"skipped Rune settings: {args.db} does not exist; launch Rune once, then re-run this script", file=sys.stderr)
        return 2
    if not args.settings.is_file():
        print(f"missing settings file: {args.settings}", file=sys.stderr)
        return 2
    if not args.force and rune_running():
        print(
            "Rune is running and will overwrite the database on its next save; "
            "close Rune, then re-run this script (or set the layout in Settings)",
            file=sys.stderr,
        )
        return 3

    updates = json.loads(args.settings.read_text())
    sidebar_updates = updates.pop("sidebar_view", None)
    try:
        connection = sqlite3.connect(args.db, timeout=10)
    except sqlite3.Error as error:
        print(f"cannot open Rune settings database: {error}", file=sys.stderr)
        return 2

    try:
        connection.execute("PRAGMA busy_timeout = 5000")
        row = connection.execute(
            "SELECT value FROM state WHERE name = ? AND key = ?", (ROW_NAME, ROW_KEY)
        ).fetchone()
        if row is None:
            print(
                "skipped Rune settings: settings.v3 is not in the database; "
                "launch Rune once, then re-run this script",
                file=sys.stderr,
            )
            return 2

        settings = json.loads(row[0])
        changed = merge(settings, updates)

        sidebar = None
        sidebar_changed: list[str] = []
        if sidebar_updates is not None:
            sidebar_row = connection.execute(
                "SELECT value FROM state WHERE name = ? AND key = ?",
                (ROW_NAME, SIDEBAR_KEY),
            ).fetchone()
            sidebar = json.loads(sidebar_row[0]) if sidebar_row else json.loads(json.dumps(SIDEBAR_DEFAULTS))
            sidebar_changed = merge(sidebar, sidebar_updates)

        if not changed and not sidebar_changed:
            print("Rune settings already current")
            return 0

        backup = args.db.with_name(
            f"{args.db.name}.bak.{time.strftime('%Y%m%d%H%M%S')}"
        )
        destination = sqlite3.connect(backup)
        try:
            connection.backup(destination)
        finally:
            destination.close()

        now = int(time.time() * 1000)
        with connection:
            if changed:
                connection.execute(
                    "UPDATE state SET value = ?, updated_at = ? WHERE name = ? AND key = ?",
                    (json.dumps(settings, separators=(",", ":")), now, ROW_NAME, ROW_KEY),
                )
            if sidebar_changed:
                value = json.dumps(sidebar, separators=(",", ":"))
                cursor = connection.execute(
                    "UPDATE state SET value = ?, updated_at = ? WHERE name = ? AND key = ?",
                    (value, now, ROW_NAME, SIDEBAR_KEY),
                )
                if cursor.rowcount == 0:
                    connection.execute(
                        "INSERT INTO state (name, key, value, updated_at) VALUES (?, ?, ?, ?)",
                        (ROW_NAME, SIDEBAR_KEY, value, now),
                    )
    except sqlite3.Error as error:
        print(f"cannot update Rune settings: {error}", file=sys.stderr)
        print("close Rune and re-run this script if the database is locked", file=sys.stderr)
        return 2
    finally:
        connection.close()

    summary = []
    if changed:
        summary.append("settings: " + ", ".join(changed))
    if sidebar_changed:
        summary.append("sidebar: " + ", ".join(sidebar_changed))
    print("updated Rune " + "; ".join(summary))
    print("restart Rune if it is open so the window reloads them")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
