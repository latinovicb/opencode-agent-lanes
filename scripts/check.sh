#!/usr/bin/env bash
# Local CI checks for the OpenCode Agent Lanes repository.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

pass() {
    printf 'PASS: %s\n' "$*"
}

command -v node >/dev/null 2>&1 || fail "node is required"
node --check plugin/init.js || fail "plugin/init.js has a syntax error"
pass "plugin/init.js syntax"

for script in install.sh setup/opencode/install.sh setup/opencode/verify-config.sh scripts/check.sh; do
    bash -n "$script" || fail "$script has a syntax error"
done
pass "shell syntax"

if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -x install.sh setup/opencode/install.sh setup/opencode/verify-config.sh scripts/check.sh \
        || fail "shellcheck"
    pass "shellcheck"
else
    printf 'WARN: shellcheck not installed; skipping (CI installs it)\n' >&2
fi

python3 - <<'PY'
from pathlib import Path
import json
import re
import tomllib

manifest = tomllib.loads(Path("plugin/plugin.toml").read_text())
if manifest.get("id") != "opencode-agent-lanes":
    raise SystemExit("plugin.toml id is wrong")
version = manifest.get("version")
if not isinstance(version, str) or not re.fullmatch(r"\d+\.\d+\.\d+", version):
    raise SystemExit(f"plugin version is {version!r}, expected X.Y.Z")
if manifest.get("contract") != "1.15":
    raise SystemExit("plugin contract is not 1.15")
if manifest.get("entry") != "init.js":
    raise SystemExit("plugin entry is not init.js")
if "server-write" not in (manifest.get("capabilities") or []):
    raise SystemExit("plugin.toml must declare the server-write capability")

changelog = Path("CHANGELOG.md").read_text()
latest = re.search(r"^##\s+(\S+)", changelog, re.M)
if latest is None:
    raise SystemExit("CHANGELOG has no release heading")
if latest.group(1) != version:
    raise SystemExit(
        f"plugin version {version!r} does not match newest CHANGELOG heading {latest.group(1)!r}"
    )

config = json.loads(Path("setup/opencode/opencode.jsonc").read_text())
expected = {"providerID": "opencode-go", "model": "deepseek-v4.1-flash", "variant": "max"}
if config.get("model") != expected:
    raise SystemExit(f"root model is {config.get('model')!r}")
if config.get("default_agent") != "orchestrator":
    raise SystemExit("default_agent is not orchestrator")
if config.get("experimental", {}).get("subagent_depth") != 1:
    raise SystemExit("subagent_depth is not 1")

settings = json.loads(Path("setup/opencode/rune-settings.json").read_text())
navigation = settings.get("navigation", {})
expected_navigation = {
    "mode": "sessions",
    "sidebarSort": "manual",
    "groupBy": "none",
    "manualGroupBy": "project",
    "rowDetails": "compact",
    "showProject": False,
    "showServer": False,
    "showTime": False,
    "rowActions": ["pin"],
    "hideAction": "ask",
    "subagents": False,
}
for key, expected_value in expected_navigation.items():
    if navigation.get(key) != expected_value:
        raise SystemExit(
            f"rune-settings navigation.{key} is {navigation.get(key)!r}, expected {expected_value!r}"
        )
extra = sorted(set(navigation) - set(expected_navigation))
if extra:
    raise SystemExit(f"rune-settings navigation has unexpected keys: {extra}")
if "sidebar_view" in settings:
    raise SystemExit("rune-settings sidebar_view must be removed (legacy state)")

for path in sorted(Path("setup/opencode/agents").glob("*.md")):
    text = path.read_text()
    name = re.search(r"^name:\s*(\S+)\s*$", text, re.M)
    model = re.search(r"^model:\s*(\S+)\s*$", text, re.M)
    if not name or name.group(1) != path.stem:
        raise SystemExit(f"{path}: missing or mismatched name")
    if not model or model.group(1) != "opencode-go/deepseek-v4.1-flash#max":
        raise SystemExit(f"{path}: model must be opencode-go/deepseek-v4.1-flash#max")

print("PASS: manifest, config, agents")
PY

python3 - <<'PY'
from pathlib import Path
path = Path("setup/opencode/apply-rune-settings.py")
compile(path.read_text(encoding="utf-8"), str(path), "exec")
PY
pass "apply-rune-settings.py syntax"

settings_tmp=$(mktemp -d)
trap 'rm -rf "$settings_tmp"' EXIT
python3 - "$settings_tmp/dev/opencode.sqlite" "$settings_tmp/stable/opencode.sqlite" <<'PY'
import json, pathlib, sqlite3, sys

for path in map(pathlib.Path, sys.argv[1:]):
    path.parent.mkdir(parents=True, exist_ok=True)
    connection = sqlite3.connect(path)
    connection.execute("CREATE TABLE state (name TEXT, key TEXT, value TEXT, updated_at INTEGER)")
    connection.executemany(
        "INSERT INTO state (name, key, value, updated_at) VALUES (?, ?, ?, ?)",
        [
            (
                "opencode.global.dat",
                "settings.v3",
                json.dumps(
                    {
                        "general": {"keep": "me"},
                        "navigation": {
                            "experimentalEnabled": True,
                            "seeded": True,
                            "mode": "sessions",
                            "tabPosition": "top",
                            "groupBy": "project",
                            "rowDetails": "compact",
                            "show": "all",
                            "showDays": 14,
                            "showProject": False,
                            "showServer": False,
                            "rowActions": ["pin"],
                            "subagents": True,
                            "archived": False,
                            "runningAtBottom": False,
                            "autoArchive": "never",
                            "legacy": 1,
                        },
                    }
                ),
                0,
            ),
            (
                "opencode.global.dat",
                "sidebar.view",
                json.dumps(
                    {
                        "grouping": "none",
                        "ordering": "manual",
                        "show": {"recent": True, "subagents": False, "serverLabels": False},
                        "collapsed": {},
                    }
                ),
                0,
            ),
        ],
    )
    connection.commit()
    connection.close()
PY
RUNE_DATA_HOME="$settings_tmp/dev" \
    RUNE_STABLE_DATA_HOME="$settings_tmp/stable" \
    python3 setup/opencode/apply-rune-settings.py --force >/dev/null \
    || fail "apply-rune-settings.py did not update both channel databases"
python3 - "$settings_tmp/dev/opencode.sqlite" "$settings_tmp/stable/opencode.sqlite" <<'PY'
import glob, json, sqlite3, sys
from pathlib import Path

expected_navigation = json.loads(Path("setup/opencode/rune-settings.json").read_text())["navigation"]
obsolete = {
    "experimentalEnabled",
    "seeded",
    "show",
    "showDays",
    "tabPosition",
    "autoArchive",
    "archived",
    "runningAtBottom",
}
legacy_view = {
    "grouping": "none",
    "ordering": "manual",
    "show": {"recent": True, "subagents": False, "serverLabels": False},
    "collapsed": {},
}
for path in sys.argv[1:]:
    connection = sqlite3.connect(path)
    settings = json.loads(
        connection.execute(
            "SELECT value FROM state WHERE name = ? AND key = ?",
            ("opencode.global.dat", "settings.v3"),
        ).fetchone()[0]
    )
    navigation = settings.get("navigation", {})
    if navigation != expected_navigation:
        raise SystemExit(f"{path}: navigation settings not replaced: {navigation!r}")
    if obsolete.intersection(navigation):
        raise SystemExit(f"{path}: obsolete navigation keys remain: {obsolete.intersection(navigation)!r}")
    if settings.get("general", {}).get("keep") != "me":
        raise SystemExit(f"{path}: existing general settings were not preserved")
    view = json.loads(
        connection.execute(
            "SELECT value FROM state WHERE name = ? AND key = ?",
            ("opencode.global.dat", "sidebar.view"),
        ).fetchone()[0]
    )
    if view != legacy_view:
        raise SystemExit(f"{path}: legacy sidebar.view row was modified: {view!r}")
    if not glob.glob(f"{path}.bak.*"):
        raise SystemExit(f"{path}: no backup was created")
PY
rm -rf "$settings_tmp"
trap - EXIT
pass "apply-rune-settings.py applies v2.6.4 layout and preserves both channel databases"

"$repo/setup/opencode/install.sh" --dry-run >/dev/null || fail "setup installer dry-run"
pass "setup installer dry-run"

if "$repo/install.sh" >/dev/null 2>&1; then
    fail "install.sh accepted no arguments"
fi

install_tmp=$(mktemp -d)
trap 'rm -rf "$install_tmp"' EXIT
HOME="$install_tmp/home" \
    RUNE_DATA_HOME="$install_tmp/rune" \
    RUNE_STABLE_DATA_HOME="$install_tmp/rune-stable" \
    OPENCODE_CONFIG_HOME="$install_tmp/opencode" \
    "$repo/install.sh" --all >/dev/null || fail "install.sh --all"
[ -L "$install_tmp/rune/plugins/opencode-agent-lanes" ] || fail "plugin link missing"
[ -L "$install_tmp/rune-stable/plugins/opencode-agent-lanes" ] || fail "stable plugin link missing"
[ -f "$install_tmp/opencode/AGENTS.md" ] || fail "AGENTS.md copy missing"
[ -f "$install_tmp/opencode/agents/verifier.md" ] || fail "agent copy missing"
rm -rf "$install_tmp"
trap - EXIT
pass "install.sh --all (temporary HOME)"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git ls-tree -r --name-only HEAD | LC_ALL=C sort > "$tmp/tree"
git archive --format=tar HEAD | tar -tf - | grep -v '/$' | LC_ALL=C sort > "$tmp/archive"
diff -u "$tmp/tree" "$tmp/archive" || fail "archive tree differs from HEAD"
pass "archive tree matches HEAD"

git diff --check || fail "whitespace errors"
pass "git diff --check"
