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

json.loads(Path("setup/opencode/rune-settings.json").read_text())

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

"$repo/setup/opencode/install.sh" --dry-run >/dev/null || fail "setup installer dry-run"
pass "setup installer dry-run"

if "$repo/install.sh" >/dev/null 2>&1; then
    fail "install.sh accepted no arguments"
fi

install_tmp=$(mktemp -d)
trap 'rm -rf "$install_tmp"' EXIT
HOME="$install_tmp/home" \
    RUNE_DATA_HOME="$install_tmp/rune" \
    OPENCODE_CONFIG_HOME="$install_tmp/opencode" \
    "$repo/install.sh" --all >/dev/null || fail "install.sh --all"
[ -L "$install_tmp/rune/plugins/opencode-agent-lanes" ] || fail "plugin link missing"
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
