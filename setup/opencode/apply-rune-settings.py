#!/usr/bin/env python3
"""Apply the repo's OpenCode Dev/stable (Rune) UI settings to their SQLite state.

OpenCode Dev and stable store preferences in
`<data>/rune-opencode/opencode.sqlite` and
`<data>/rune-opencode.stable/opencode.sqlite` (honoring `RUNE_DATA_HOME`,
`RUNE_STABLE_DATA_HOME` and `XDG_DATA_HOME`) under the `state` table row
`opencode.global.dat` / `settings.v3`. There is no JSON config file; run this
while OpenCode Dev and stable are closed after deploying the OpenCode setup.

The repo's `navigation` object replaces the stored one so obsolete
#72118-era keys are removed; other sections merge recursively, preserving
unknown keys. The database is backed up before the first write. If OpenCode
Dev or stable is running, restart it afterwards so the window reloads the
stored settings.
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
NAVIGATION_KEY = "navigation"
RUNE_PROCESS_NAMES = {"opencode", "opencode-dev", "opencode-rune"}
CHANNEL_LABELS = {"dev": "OpenCode Dev", "stable": "OpenCode stable"}


def rune_running() -> list[str]:
    """Processes while an OpenCode Dev/stable Rune window is alive; it rewrites state on save."""
    proc = pathlib.Path("/proc")
    if not proc.is_dir():
        return []
    found: list[str] = []
    for entry in proc.glob("[0-9]*/comm"):
        try:
            comm = entry.read_text().strip()
        except OSError:
            continue
        if comm in RUNE_PROCESS_NAMES:
            found.append(f"{comm} (pid {entry.parent.name})")
    return sorted(found)


def channel_db_paths() -> dict[str, pathlib.Path]:
    xdg_data = os.environ.get("XDG_DATA_HOME") or pathlib.Path.home() / ".local" / "share"
    dev_data = os.environ.get("RUNE_DATA_HOME") or pathlib.Path(xdg_data) / "rune-opencode"
    stable_data = os.environ.get("RUNE_STABLE_DATA_HOME") or pathlib.Path(xdg_data) / "rune-opencode.stable"
    return {
        "dev": pathlib.Path(dev_data) / "opencode.sqlite",
        "stable": pathlib.Path(stable_data) / "opencode.sqlite",
    }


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


def apply_db(label: str, db: pathlib.Path, updates: dict) -> tuple[int, bool]:
    try:
        connection = sqlite3.connect(db, timeout=10)
    except sqlite3.Error as error:
        print(f"cannot open {label} settings database: {error}", file=sys.stderr)
        return 2, False

    try:
        connection.execute("PRAGMA busy_timeout = 5000")
        row = connection.execute(
            "SELECT value FROM state WHERE name = ? AND key = ?", (ROW_NAME, ROW_KEY)
        ).fetchone()
        if row is None:
            print(
                f"skipped {label} settings: settings.v3 is not in the database; "
                f"launch {label} once, then re-run this script",
                file=sys.stderr,
            )
            return 2, False

        settings = json.loads(row[0])
        navigation = updates.get(NAVIGATION_KEY)
        changed = merge(settings, {key: value for key, value in updates.items() if key != NAVIGATION_KEY})
        if navigation is not None and settings.get(NAVIGATION_KEY) != navigation:
            settings[NAVIGATION_KEY] = navigation
            changed.append(NAVIGATION_KEY)

        if not changed:
            print(f"{label} settings already current")
            return 0, False

        backup = db.with_name(f"{db.name}.bak.{time.strftime('%Y%m%d%H%M%S')}")
        destination = sqlite3.connect(backup)
        try:
            connection.backup(destination)
        finally:
            destination.close()

        now = int(time.time() * 1000)
        with connection:
            connection.execute(
                "UPDATE state SET value = ?, updated_at = ? WHERE name = ? AND key = ?",
                (json.dumps(settings, separators=(",", ":")), now, ROW_NAME, ROW_KEY),
            )
    except sqlite3.Error as error:
        print(f"cannot update {label} settings: {error}", file=sys.stderr)
        print("close OpenCode Dev and OpenCode stable and re-run this script if the database is locked", file=sys.stderr)
        return 2, False
    finally:
        connection.close()

    print(f"updated {label} settings: {', '.join(changed)}")
    return 0, True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--db",
        type=pathlib.Path,
        default=None,
        help="apply to one explicit SQLite database instead of the channel paths",
    )
    parser.add_argument(
        "--channel",
        choices=("dev", "stable", "all"),
        default="all",
        help="which OpenCode channel's UI database to update (default: all existing)",
    )
    parser.add_argument(
        "--settings",
        type=pathlib.Path,
        default=pathlib.Path(__file__).resolve().parent / "rune-settings.json",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="write even when an OpenCode Dev/stable window is running (for tests)",
    )
    args = parser.parse_args()

    if not args.settings.is_file():
        print(f"missing settings file: {args.settings}", file=sys.stderr)
        return 2

    targets: list[tuple[str, pathlib.Path]] = []
    if args.db is not None:
        label = CHANNEL_LABELS.get(args.channel, "OpenCode")
        if not args.db.is_file():
            print(
                f"skipped {label} settings: {args.db} does not exist; launch {label} once, then re-run this script",
                file=sys.stderr,
            )
            return 2
        targets.append((label, args.db))
    else:
        paths = channel_db_paths()
        channels = ("dev", "stable") if args.channel == "all" else (args.channel,)
        for channel in channels:
            label = CHANNEL_LABELS[channel]
            db = paths[channel]
            if db.is_file():
                targets.append((label, db))
            else:
                print(
                    f"skipped {label} settings: {db} does not exist; launch {label} once, then re-run this script",
                    file=sys.stderr,
                )
        if not targets:
            return 2

    if not args.force:
        running = rune_running()
        if running:
            print(
                "OpenCode Dev or OpenCode stable is running "
                f"({', '.join(running)}) and will overwrite the database on its next save; "
                "close OpenCode Dev and OpenCode stable, then re-run this script "
                "(or set the layout in Settings)",
                file=sys.stderr,
            )
            return 3

    updates = json.loads(args.settings.read_text())
    if not isinstance(updates.get(NAVIGATION_KEY), dict):
        print(f"missing navigation object in settings file: {args.settings}", file=sys.stderr)
        return 2

    result = 0
    updated_any = False
    for label, db in targets:
        code, updated = apply_db(label, db, updates)
        updated_any = updated_any or updated
        if code != 0 and result == 0:
            result = code
    if updated_any:
        print("restart OpenCode Dev and/or OpenCode stable if open so the window reloads them")
    return result


if __name__ == "__main__":
    raise SystemExit(main())
