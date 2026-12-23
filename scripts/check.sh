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
for script in plugin/init.js plugin/server.mjs plugin/lane-policy.mjs plugin/lane-agents.mjs plugin/legacy-config.mjs; do
    node --check "$script" || fail "$script has a syntax error"
done
pass "plugin syntax"

node scripts/test-server.mjs || fail "server plugin test"
pass "server plugin test"

node scripts/test-legacy-config.mjs || fail "legacy config repair test"
pass "legacy config repair test"

for script in install.sh setup/opencode/install.sh setup/opencode/verify-config.sh scripts/check.sh scripts/publish-plugin.sh scripts/migrate-legacy.sh; do
    bash -n "$script" || fail "$script has a syntax error"
done
pass "shell syntax"

if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -x install.sh setup/opencode/install.sh setup/opencode/verify-config.sh scripts/check.sh \
        scripts/migrate-legacy.sh \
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

package = json.loads(Path("package.json").read_text())
if package.get("name") != "opencode-agent-lanes":
    raise SystemExit(f"package.json name is {package.get('name')!r}")
if package.get("version") != version:
    raise SystemExit(
        f"package.json version {package.get('version')!r} does not match plugin.toml version {version!r}"
    )
if package.get("license") != "MIT":
    raise SystemExit(f"package.json license is {package.get('license')!r}, expected MIT")
exports = package.get("exports") or {}
if exports.get(".") != "./plugin/server.mjs":
    raise SystemExit(
        f"package.json exports['.'] is {exports.get('.')!r}, expected './plugin/server.mjs'"
    )
if exports.get("./gui-experimental") != "./plugin/plugin.toml":
    raise SystemExit(
        f"package.json exports['./gui-experimental'] is {exports.get('./gui-experimental')!r}, "
        "expected './plugin/plugin.toml'"
    )
for export_target in ("./plugin/server.mjs", "./plugin/plugin.toml"):
    if not Path(export_target).is_file():
        raise SystemExit(f"package.json export target {export_target!r} does not exist")
package_files = package.get("files") or []
for required_file in (
    "plugin/plugin.toml",
    "plugin/init.js",
    "plugin/server.mjs",
    "plugin/legacy-config.mjs",
    "plugin/lane-policy.mjs",
    "plugin/lane-agents.mjs",
    "README.md",
    "SPEC.md",
    "CHANGELOG.md",
    "LICENSE",
):
    if required_file not in package_files:
        raise SystemExit(f"package.json files is missing {required_file!r}")
if (package.get("publishConfig") or {}).get("access") != "public":
    raise SystemExit("package.json publishConfig.access must be 'public'")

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
python3 - "$settings_tmp/stable/opencode.sqlite" <<'PY'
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
RUNE_STABLE_DATA_HOME="$settings_tmp/stable" \
    python3 setup/opencode/apply-rune-settings.py --force >/dev/null \
    || fail "apply-rune-settings.py did not update the stable database"
python3 - "$settings_tmp/stable/opencode.sqlite" <<'PY'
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
pass "apply-rune-settings.py applies v2.6.4 layout and preserves the stable database"

if "$repo/install.sh" >/dev/null 2>&1; then
    fail "install.sh accepted no arguments"
fi
status=0
"$repo/install.sh" --force >/dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "install.sh --force without setup should exit 2 (got $status)"
status=0
"$repo/install.sh" --plugin --force >/dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "install.sh --plugin --force should exit 2 (got $status)"

setup_tmp=$(mktemp -d)
trap 'rm -rf "$setup_tmp"' EXIT

dry_dest="$setup_tmp/dry/opencode"
OPENCODE_CONFIG_HOME="$dry_dest" \
    "$repo/setup/opencode/install.sh" --dry-run >"$setup_tmp/dry.out" \
    || fail "setup installer dry-run"
[ ! -e "$setup_tmp/dry" ] || fail "setup installer dry-run created files"
grep -Fq "would install $dry_dest/AGENTS.md" "$setup_tmp/dry.out" \
    || fail "setup installer dry-run did not report missing file"
pass "setup installer dry-run"

dry_force_dest="$setup_tmp/dry-force/opencode"
mkdir -p "$dry_force_dest"
printf 'custom agents\n' > "$dry_force_dest/AGENTS.md"
OPENCODE_CONFIG_HOME="$dry_force_dest" \
    "$repo/setup/opencode/install.sh" --dry-run --force >"$setup_tmp/dry-force.out" \
    || fail "setup installer dry-run --force"
grep -Fq "would back up $dry_force_dest/AGENTS.md -> $dry_force_dest/AGENTS.md.bak." \
    "$setup_tmp/dry-force.out" || fail "dry-run --force did not show backup"
grep -Fq "and install $dry_force_dest/AGENTS.md" "$setup_tmp/dry-force.out" \
    || fail "dry-run --force did not show install"
[ "$(cat "$dry_force_dest/AGENTS.md")" = "custom agents" ] \
    || fail "dry-run --force changed a file"
[ ! -e "$dry_force_dest/opencode.jsonc" ] || fail "dry-run --force created files"
if find "$dry_force_dest" -name '*.bak.*' | grep -q .; then
    fail "dry-run --force created a backup"
fi
rm -rf "$setup_tmp/dry-force"
pass "setup installer dry-run --force"

fresh_dest="$setup_tmp/fresh/opencode"
OPENCODE_CONFIG_HOME="$fresh_dest" \
    "$repo/setup/opencode/install.sh" >"$setup_tmp/fresh.out" \
    || fail "setup installer fresh install"
cmp -s "$repo/setup/opencode/AGENTS.md" "$fresh_dest/AGENTS.md" || fail "fresh AGENTS.md missing"
cmp -s "$repo/setup/opencode/opencode.jsonc" "$fresh_dest/opencode.jsonc" \
    || fail "fresh opencode.jsonc missing"
for f in "$repo/setup/opencode"/agents/*.md; do
    cmp -s "$f" "$fresh_dest/agents/$(basename "$f")" || fail "fresh agent missing: $f"
done
grep -Fq "installed 10, unchanged 0, skipped 0 in $fresh_dest" "$setup_tmp/fresh.out" \
    || fail "fresh install summary is wrong"
OPENCODE_CONFIG_HOME="$fresh_dest" \
    "$repo/setup/opencode/install.sh" >"$setup_tmp/identical.out" \
    || fail "setup installer rerun"
grep -Fq "unchanged $fresh_dest/AGENTS.md" "$setup_tmp/identical.out" \
    || fail "identical file was not reported unchanged"
grep -Fq "installed 0, unchanged 10, skipped 0 in $fresh_dest" "$setup_tmp/identical.out" \
    || fail "identical rerun summary is wrong"
pass "setup installer fresh install and identical rerun"

skip_dest="$setup_tmp/skip/opencode"
mkdir -p "$skip_dest/agents"
printf 'custom agents\n' > "$skip_dest/AGENTS.md"
printf 'custom config\n' > "$skip_dest/opencode.jsonc"
printf 'symlink target\n' > "$setup_tmp/target-file"
ln -s "$setup_tmp/target-file" "$skip_dest/agents/verifier.md"
ln -s /nonexistent/lane-broken "$skip_dest/agents/planner.md"
printf 'custom agent\n' > "$skip_dest/agents/custom.md"
OPENCODE_CONFIG_HOME="$skip_dest" \
    "$repo/setup/opencode/install.sh" --dry-run >"$setup_tmp/skip-dry.out" \
    || fail "setup installer skip dry-run"
grep -Fq "would skip $skip_dest/AGENTS.md (exists and differs; use --force to replace)" \
    "$setup_tmp/skip-dry.out" || fail "skip dry-run did not report differing file"
grep -Fq "would install $skip_dest/agents/orchestrator.md" "$setup_tmp/skip-dry.out" \
    || fail "skip dry-run did not report missing file"
[ ! -e "$skip_dest/agents/orchestrator.md" ] || fail "skip dry-run created files"
[ "$(cat "$skip_dest/AGENTS.md")" = "custom agents" ] || fail "skip dry-run changed a file"
OPENCODE_CONFIG_HOME="$skip_dest" \
    "$repo/setup/opencode/install.sh" >"$setup_tmp/skip.out" \
    || fail "setup installer skip-existing"
[ "$(cat "$skip_dest/AGENTS.md")" = "custom agents" ] || fail "differing file was replaced"
[ "$(cat "$skip_dest/opencode.jsonc")" = "custom config" ] || fail "differing config was replaced"
[ -L "$skip_dest/agents/verifier.md" ] || fail "valid symlink was replaced"
[ "$(readlink "$skip_dest/agents/verifier.md")" = "$setup_tmp/target-file" ] \
    || fail "valid symlink target changed"
[ -L "$skip_dest/agents/planner.md" ] || fail "broken symlink was replaced"
[ "$(readlink "$skip_dest/agents/planner.md")" = "/nonexistent/lane-broken" ] \
    || fail "broken symlink target changed"
[ "$(cat "$skip_dest/agents/custom.md")" = "custom agent" ] || fail "extra agent was changed"
grep -Fq "skipped $skip_dest/AGENTS.md (exists and differs; use --force to replace)" \
    "$setup_tmp/skip.out" || fail "skip did not report differing file"
grep -Fq "keeping existing agent $skip_dest/agents/custom.md (not in $repo/setup/opencode/agents)" \
    "$setup_tmp/skip.out" || fail "extra agent was not reported as kept"
grep -Fq "installed 6, unchanged 0, skipped 4 in $skip_dest" "$setup_tmp/skip.out" \
    || fail "skip summary is wrong"
grep -Fq "note: existing files kept; use --force to back up and replace" \
    "$setup_tmp/skip.out" || fail "skip note missing"
if find "$skip_dest" -name '*.bak.*' | grep -q .; then
    fail "default skip created backups"
fi
pass "setup installer keeps differing files, symlinks and extra agents"

OPENCODE_CONFIG_HOME="$skip_dest" \
    "$repo/setup/opencode/install.sh" --force >"$setup_tmp/force.out" \
    || fail "setup installer --force"
cmp -s "$repo/setup/opencode/AGENTS.md" "$skip_dest/AGENTS.md" || fail "--force did not replace AGENTS.md"
cmp -s "$repo/setup/opencode/opencode.jsonc" "$skip_dest/opencode.jsonc" \
    || fail "--force did not replace opencode.jsonc"
cmp -s "$repo/setup/opencode/agents/verifier.md" "$skip_dest/agents/verifier.md" \
    || fail "--force did not replace symlinked agent"
cmp -s "$repo/setup/opencode/agents/planner.md" "$skip_dest/agents/planner.md" \
    || fail "--force did not replace broken-symlink agent"
[ ! -L "$skip_dest/AGENTS.md" ] || fail "--force AGENTS.md is still a symlink"
[ ! -L "$skip_dest/agents/verifier.md" ] || fail "--force symlink was not replaced"
[ "$(cat "$skip_dest/agents/custom.md")" = "custom agent" ] || fail "--force changed extra agent"
backup_count=$(find "$skip_dest" -name '*.bak.*' | wc -l | tr -d ' ')
[ "$backup_count" -eq 4 ] || fail "--force created $backup_count backups, expected 4"
agents_backup=$(find "$skip_dest" -maxdepth 1 -name 'AGENTS.md.bak.*' -print -quit)
[ -n "$agents_backup" ] || fail "--force did not back up AGENTS.md"
basename "$agents_backup" | grep -Eq '^AGENTS\.md\.bak\.[0-9]{14}(-[0-9]+)?$' \
    || fail "backup name is wrong: $agents_backup"
[ "$(cat "$agents_backup")" = "custom agents" ] || fail "AGENTS.md backup content changed"
config_backup=$(find "$skip_dest" -maxdepth 1 -name 'opencode.jsonc.bak.*' -print -quit)
if [ -z "$config_backup" ] || [ "$(cat "$config_backup")" != "custom config" ]; then
    fail "opencode.jsonc backup is wrong"
fi
verifier_backup=$(find "$skip_dest/agents" -maxdepth 1 -name 'verifier.md.bak.*' -print -quit)
if [ -z "$verifier_backup" ] || [ ! -L "$verifier_backup" ] \
    || [ "$(readlink "$verifier_backup")" != "$setup_tmp/target-file" ]; then
    fail "valid symlink backup is wrong"
fi
planner_backup=$(find "$skip_dest/agents" -maxdepth 1 -name 'planner.md.bak.*' -print -quit)
if [ -z "$planner_backup" ] || [ ! -L "$planner_backup" ] \
    || [ "$(readlink "$planner_backup")" != "/nonexistent/lane-broken" ]; then
    fail "broken symlink backup is wrong"
fi
grep -Fq "installed 4, unchanged 6, skipped 0 in $skip_dest" "$setup_tmp/force.out" \
    || fail "--force summary is wrong"
pass "setup installer --force backs up and replaces while keeping extra agents"

dir_dest="$setup_tmp/dir/opencode"
mkdir -p "$dir_dest/AGENTS.md"
OPENCODE_CONFIG_HOME="$dir_dest" \
    "$repo/setup/opencode/install.sh" >/dev/null \
    || fail "setup installer should skip an existing directory by default"
[ -d "$dir_dest/AGENTS.md" ] || fail "default install replaced a directory"
status=0
OPENCODE_CONFIG_HOME="$dir_dest" \
    "$repo/setup/opencode/install.sh" --force >"$setup_tmp/dir.out" 2>"$setup_tmp/dir.err" \
    || status=$?
[ "$status" -eq 1 ] || fail "--force on a directory should exit 1 (got $status)"
[ -d "$dir_dest/AGENTS.md" ] || fail "--force replaced a directory"
grep -Fq "refusing to replace directory $dir_dest/AGENTS.md" "$setup_tmp/dir.err" \
    || fail "--force directory refusal message missing"
rm -rf "$setup_tmp"
trap - EXIT
pass "setup installer refuses to replace a directory with --force"

install_tmp=$(mktemp -d)
trap 'rm -rf "$install_tmp"' EXIT
HOME="$install_tmp/home" \
    RUNE_STABLE_DATA_HOME="$install_tmp/rune-stable" \
    OPENCODE_CONFIG_HOME="$install_tmp/opencode" \
    "$repo/install.sh" --all >/dev/null || fail "install.sh --all"
[ -L "$install_tmp/rune-stable/plugins/opencode-agent-lanes" ] || fail "stable plugin link missing"
[ -f "$install_tmp/opencode/AGENTS.md" ] || fail "AGENTS.md copy missing"
[ -f "$install_tmp/opencode/agents/verifier.md" ] || fail "agent copy missing"
printf 'custom agents\n' > "$install_tmp/opencode/AGENTS.md"
HOME="$install_tmp/home" \
    RUNE_STABLE_DATA_HOME="$install_tmp/rune-stable" \
    OPENCODE_CONFIG_HOME="$install_tmp/opencode" \
    "$repo/install.sh" --all --force >"$install_tmp/all-force.out" \
    || fail "install.sh --all --force"
cmp -s "$repo/setup/opencode/AGENTS.md" "$install_tmp/opencode/AGENTS.md" \
    || fail "install.sh --all --force did not replace AGENTS.md"
if ! find "$install_tmp/opencode" -maxdepth 1 -name 'AGENTS.md.bak.*' | grep -q .; then
    fail "install.sh --all --force did not create a backup"
fi
grep -Fq "backed up $install_tmp/opencode/AGENTS.md" "$install_tmp/all-force.out" \
    || fail "install.sh --all --force did not forward --force"
[ -L "$install_tmp/rune-stable/plugins/opencode-agent-lanes" ] || fail "stable plugin link missing"
rm -rf "$install_tmp"
trap - EXIT
pass "install.sh --all and --all --force (temporary HOME)"

migrate_tmp=$(mktemp -d)
trap 'rm -rf "$migrate_tmp"' EXIT
migrate_config="$migrate_tmp/config/opencode"
migrate_data="$migrate_tmp/data"
mkdir -p "$migrate_config/agents" "$migrate_data/rune-opencode.stable/plugins" "$migrate_data/rune-opencode/plugins"
cp "$repo/setup/opencode/AGENTS.md" "$migrate_config/AGENTS.md"
cp "$repo/setup/opencode"/agents/*.md "$migrate_config/agents/"
printf 'custom agent\n' > "$migrate_config/agents/custom.md"
printf '{ "sentinel": true }\n' > "$migrate_config/opencode.jsonc"
cp "$migrate_config/opencode.jsonc" "$migrate_tmp/opencode.jsonc.before"
ln -s "$repo/plugin" "$migrate_data/rune-opencode.stable/plugins/opencode-agent-lanes"
ln -s "$migrate_tmp/old/opencode-agent-lanes/plugin" "$migrate_data/rune-opencode/plugins/opencode-agent-lanes"
status=0
"$repo/scripts/migrate-legacy.sh" --bogus >/dev/null 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "migrate-legacy unknown argument should exit 2 (got $status)"
OPENCODE_CONFIG_HOME="$migrate_config" \
    XDG_DATA_HOME="$migrate_data" \
    RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
    "$repo/scripts/migrate-legacy.sh" --dry-run >"$migrate_tmp/dry.out" \
    || fail "migrate-legacy --dry-run"
[ ! -e "$migrate_config/legacy" ] || fail "migrate-legacy --dry-run created archive dir"
[ -f "$migrate_config/AGENTS.md" ] || fail "migrate-legacy --dry-run moved AGENTS.md"
[ -L "$migrate_data/rune-opencode.stable/plugins/opencode-agent-lanes" ] \
    || fail "migrate-legacy --dry-run moved stable plugin link"
grep -Fq "would archive $migrate_config/AGENTS.md -> $migrate_config/legacy/" "$migrate_tmp/dry.out" \
    || fail "migrate-legacy --dry-run did not report AGENTS.md"
grep -Fq "would archive $migrate_data/rune-opencode.stable/plugins/opencode-agent-lanes ->" \
    "$migrate_tmp/dry.out" || fail "migrate-legacy --dry-run did not report stable link"
grep -Fq "would archive $migrate_data/rune-opencode/plugins/opencode-agent-lanes ->" \
    "$migrate_tmp/dry.out" || fail "migrate-legacy --dry-run did not report nonstable link"
OPENCODE_CONFIG_HOME="$migrate_config" \
    XDG_DATA_HOME="$migrate_data" \
    RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
    "$repo/scripts/migrate-legacy.sh" >"$migrate_tmp/real.out" \
    || fail "migrate-legacy"
archive=$(find "$migrate_config/legacy" -mindepth 1 -maxdepth 1 -type d -print -quit)
[ -n "$archive" ] || fail "migrate-legacy created no archive dir"
[ ! -e "$migrate_config/AGENTS.md" ] || fail "migrate-legacy did not move AGENTS.md"
if [ ! -f "$archive/AGENTS.md" ] \
    || ! cmp -s "$repo/setup/opencode/AGENTS.md" "$archive/AGENTS.md"; then
    fail "migrate-legacy AGENTS.md archive is wrong"
fi
for name in orchestrator planner verifier researcher implementer test-runner asset-renderer app-operator; do
    [ ! -e "$migrate_config/agents/$name.md" ] || fail "migrate-legacy did not move $name.md"
    [ -f "$archive/agents/$name.md" ] || fail "migrate-legacy archive missing $name.md"
    cmp -s "$repo/setup/opencode/agents/$name.md" "$archive/agents/$name.md" \
        || fail "migrate-legacy archive content changed for $name.md"
done
[ "$(cat "$migrate_config/agents/custom.md")" = "custom agent" ] \
    || fail "migrate-legacy changed custom agent"
cmp -s "$migrate_tmp/opencode.jsonc.before" "$migrate_config/opencode.jsonc" \
    || fail "migrate-legacy changed opencode.jsonc"
if [ ! -L "$archive/rune-plugins/stable/opencode-agent-lanes" ] \
    || [ "$(readlink "$archive/rune-plugins/stable/opencode-agent-lanes")" != "$repo/plugin" ]; then
    fail "migrate-legacy stable symlink archive is wrong"
fi
if [ ! -L "$archive/rune-plugins/nonstable/opencode-agent-lanes" ] \
    || [ "$(readlink "$archive/rune-plugins/nonstable/opencode-agent-lanes")" != "$migrate_tmp/old/opencode-agent-lanes/plugin" ]; then
    fail "migrate-legacy nonstable symlink archive is wrong"
fi
if [ -e "$migrate_data/rune-opencode.stable/plugins/opencode-agent-lanes" ] \
    || [ -L "$migrate_data/rune-opencode.stable/plugins/opencode-agent-lanes" ]; then
    fail "migrate-legacy left stable plugin link"
fi
if [ -e "$migrate_data/rune-opencode/plugins/opencode-agent-lanes" ] \
    || [ -L "$migrate_data/rune-opencode/plugins/opencode-agent-lanes" ]; then
    fail "migrate-legacy left nonstable plugin link"
fi
grep -Fq "archived $migrate_config/AGENTS.md -> $archive/AGENTS.md" "$migrate_tmp/real.out" \
    || fail "migrate-legacy did not report archived AGENTS.md"
OPENCODE_CONFIG_HOME="$migrate_config" \
    XDG_DATA_HOME="$migrate_data" \
    RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
    "$repo/scripts/migrate-legacy.sh" >"$migrate_tmp/second.out" \
    || fail "migrate-legacy second run"
grep -Fq "no legacy reference setup files or plugin symlinks found" "$migrate_tmp/second.out" \
    || fail "migrate-legacy second run did not report nothing found"
legacy_count=$(find "$migrate_config/legacy" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
[ "$legacy_count" -eq 1 ] || fail "migrate-legacy second run created $legacy_count archive dirs"
legacy_cfg_home="$migrate_tmp/legacycfg"
mkdir -p "$legacy_cfg_home"
cp "$repo/scripts/fixtures/legacy-opencode.jsonc" "$legacy_cfg_home/opencode.jsonc"
OPENCODE_CONFIG_HOME="$legacy_cfg_home" \
    XDG_DATA_HOME="$migrate_data" \
    RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
    "$repo/scripts/migrate-legacy.sh" >"$migrate_tmp/legacycfg.out" \
    || fail "migrate-legacy legacy opencode.jsonc"
[ ! -e "$legacy_cfg_home/opencode.jsonc" ] \
    || fail "migrate-legacy did not move legacy reference opencode.jsonc"
cfg_archive=$(find "$legacy_cfg_home/legacy" -mindepth 1 -maxdepth 1 -type d -print -quit)
[ -n "$cfg_archive" ] || fail "migrate-legacy legacy opencode.jsonc created no archive"
cmp -s "$repo/scripts/fixtures/legacy-opencode.jsonc" "$cfg_archive/opencode.jsonc" \
    || fail "migrate-legacy legacy opencode.jsonc archive is wrong"
grep -Fq "archived $legacy_cfg_home/opencode.jsonc -> $cfg_archive/opencode.jsonc" \
    "$migrate_tmp/legacycfg.out" || fail "migrate-legacy did not report legacy opencode.jsonc"
top_config="$migrate_tmp/top/opencode"
mkdir -p "$top_config"
cp "$repo/setup/opencode/AGENTS.md" "$top_config/AGENTS.md"
OPENCODE_CONFIG_HOME="$top_config" \
    XDG_DATA_HOME="$migrate_data" \
    RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
    "$repo/install.sh" --migrate-legacy >"$migrate_tmp/top.out" \
    || fail "install.sh --migrate-legacy"
[ ! -e "$top_config/AGENTS.md" ] || fail "install.sh --migrate-legacy did not move AGENTS.md"
grep -Fq "archived $top_config/AGENTS.md -> $top_config/legacy/" "$migrate_tmp/top.out" \
    || fail "install.sh --migrate-legacy did not report archived AGENTS.md"
for extra in --plugin --setup --all --force; do
    status=0
    OPENCODE_CONFIG_HOME="$top_config" \
        XDG_DATA_HOME="$migrate_data" \
        RUNE_STABLE_DATA_HOME="$migrate_data/rune-opencode.stable" \
        "$repo/install.sh" --migrate-legacy "$extra" >/dev/null 2>&1 || status=$?
    [ "$status" -eq 2 ] || fail "install.sh --migrate-legacy $extra should exit 2 (got $status)"
done
rm -rf "$migrate_tmp"
trap - EXIT
pass "migrate-legacy archives legacy copies and symlinks"

"$repo/scripts/publish-plugin.sh" --dry-run >/dev/null || fail "publish-plugin.sh --dry-run"
pass "publish-plugin.sh --dry-run"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git ls-tree -r --name-only HEAD | LC_ALL=C sort > "$tmp/tree"
git archive --format=tar HEAD | tar -tf - | grep -v '/$' | LC_ALL=C sort > "$tmp/archive"
diff -u "$tmp/tree" "$tmp/archive" || fail "archive tree differs from HEAD"
pass "archive tree matches HEAD"

git diff --check || fail "whitespace errors"
pass "git diff --check"
