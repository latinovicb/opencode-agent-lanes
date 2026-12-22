#!/usr/bin/env bash
# Check that the deployed OpenCode lane setup matches this repo. Read-only.
#
# Deployment is copy-based: run install.sh --setup after editing here. It is
# non-destructive by default and keeps differing files and symlinks; use
# install.sh --setup --force to back them up and replace them. This script checks
# for exact copies and fails if a deployed file is missing, still a symlink, or
# differs from source. It checks the OpenCode stable layout database when present.
#
#   ./setup/opencode/verify-config.sh           # copies, config, agents, models, layout
#   ./setup/opencode/verify-config.sh --smoke   # also spawn one verifier child
set -euo pipefail

setup=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
config_home=${OPENCODE_CONFIG_HOME:-"$HOME/.config/opencode"}
smoke=0

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

fail() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}

pass() {
    printf 'PASS: %s\n' "$*"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --smoke) smoke=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; fail "unknown argument: $1" ;;
    esac
done

command -v opencode >/dev/null 2>&1 || fail "opencode is not on PATH"
command -v python3 >/dev/null 2>&1 || fail "python3 is not on PATH"

workdir=$(mktemp -d)
trap 'rm -rf -- "${workdir:-}"' EXIT

check_copy() {
    local source=$1 target=$2
    [ -f "$target" ] || fail "$target is missing (run install.sh --setup)"
    if [ -L "$target" ]; then
        fail "$target is still a symlink (run install.sh --setup --force to replace it, or keep your file)"
    fi
    cmp -s -- "$source" "$target" \
        || fail "$target differs from $source (run install.sh --setup --force to replace it, or keep your file)"
}

check_copy "$setup/AGENTS.md" "$config_home/AGENTS.md"
check_copy "$setup/opencode.jsonc" "$config_home/opencode.jsonc"
for agent_file in "$setup"/agents/*.md; do
    check_copy "$agent_file" "$config_home/agents/$(basename "$agent_file")"
done
pass "repo files are copied into $config_home"

check_config() {
    opencode debug config >"$workdir/config.json" 2>"$workdir/config.err" \
        || return 2
    python3 - "$workdir/config.json" "$config_home/opencode.jsonc" "$config_home/opencode.json" <<'PY'
import json, pathlib, sys

documents = json.load(open(sys.argv[1]))
want = pathlib.Path(sys.argv[2]).resolve()
doc = next(
    (
        d for d in documents
        if d.get("type") == "document"
        and d.get("path")
        and pathlib.Path(d["path"]).resolve() == want
    ),
    None,
)
if doc is None:
    sys.exit("the deployed opencode.jsonc is not loaded by opencode")
info = doc.get("info", {})
if info.get("$schema") != "https://opencode.ai/config.json":
    sys.exit("config $schema is missing or wrong")
root_model = info.get("model")
if isinstance(root_model, dict):
    provider = root_model.get("providerID")
    name = root_model.get("model")
    variant = root_model.get("variant")
    root_model = f"{provider}/{name}" + (f"#{variant}" if variant else "")
if root_model != "opencode-go/deepseek-v4.1-flash#max":
    sys.exit(f"root model is {info.get('model')!r}, expected deepseek-v4.1-flash#max")
if info.get("default_agent") != "orchestrator":
    sys.exit(f"default_agent is {info.get('default_agent')!r}, expected orchestrator")
if info.get("update") != "notify":
    sys.exit(f"update policy is {info.get('update')!r}, expected 'notify'")
if info.get("experimental", {}).get("subagent_depth") != 1:
    sys.exit("experimental.subagent_depth must be 1")
rule = {"action": "subagent", "resource": "*", "effect": "deny"}
if rule not in info.get("permissions", []):
    sys.exit("global subagent deny rule is missing")
agents = info.get("agents", {})
for builtin in ("general", "explore"):
    if agents.get(builtin, {}).get("hidden") is not True:
        sys.exit(f"built-in {builtin} is not hidden")
build_model = agents.get("build", {}).get("model")
if isinstance(build_model, dict):
    build_model = f"{build_model.get('providerID')}/{build_model.get('model')}#{build_model.get('variant')}"
if build_model != "opencode-go/deepseek-v4.1-flash#max":
    sys.exit(f"built-in build model is {build_model!r}, expected deepseek-v4.1-flash#max")
local_config = pathlib.Path(sys.argv[3]).resolve()
if local_config.is_file() and not any(
    d.get("type") == "document"
    and d.get("path")
    and pathlib.Path(d["path"]).resolve() == local_config
    for d in documents
):
    sys.exit(f"the machine-local config {local_config} is not loaded")
print("PASS: config documents load with the lane defaults")
PY
}

config_ok=0
for _ in 1 2 3 4 5 6 7 8 9 10; do
    if check_config 2>"$workdir/config-check.err"; then
        config_ok=1
        break
    fi
    sleep 0.5
done
if [ "$config_ok" -ne 1 ]; then
    if [ -s "$workdir/config.err" ]; then
        cat -- "$workdir/config.err" >&2
    fi
    cat -- "$workdir/config-check.err" >&2
    fail "the deployed opencode.jsonc did not reload within 5 s"
fi

opencode debug agents >"$workdir/agents.json" 2>"$workdir/agents.err" \
    || { cat -- "$workdir/agents.err" >&2; fail "opencode debug agents failed"; }
python3 - "$workdir/agents.json" "$setup/agents" <<'PY'
import json, pathlib, re, sys

agents = {a["id"]: a for a in json.load(open(sys.argv[1]))}
agents_dir = pathlib.Path(sys.argv[2])
expected = {}
for path in sorted(agents_dir.glob("*.md")):
    text = path.read_text(encoding="utf-8")
    match = re.match(r"^---\s*\n(.*?)\n---\s*(\n|$)", text, re.S)
    if not match:
        sys.exit(f"{path.name}: missing frontmatter")
    fields = {}
    for line in match.group(1).splitlines():
        if line and not line[0].isspace() and ":" in line:
            key, value = line.split(":", 1)
            fields[key.strip()] = value.strip()
    name = fields.get("name")
    if not name:
        sys.exit(f"{path.name}: missing name:")
    if name != path.stem:
        sys.exit(f"{path.name}: name {name!r} does not match the filename")
    if "/" in name:
        sys.exit(f"{name}: agent id must not be nested")
    if not fields.get("mode") or not fields.get("model"):
        sys.exit(f"{path.name}: missing mode or model")
    expected[name] = (fields["mode"], fields["model"])

if len(expected) != 8:
    sys.exit(f"expected 8 role agents, found {len(expected)}: {sorted(expected)}")

def split_model(reference):
    provider, rest = reference.split("/", 1)
    model_id, _, variant = rest.partition("#")
    return provider, model_id, variant

for name, (mode, reference) in expected.items():
    agent = agents.get(name)
    if agent is None:
        sys.exit(f"role agent {name} is not registered (run install.sh --setup)")
    if agent.get("mode") != mode:
        sys.exit(f"{name} mode is {agent.get('mode')!r}, expected {mode!r}")
    bound = agent.get("model")
    if not isinstance(bound, dict):
        sys.exit(f"{name} model is not resolved by OpenCode: {bound!r}")
    provider, model_id, variant = split_model(reference)
    if f"{bound.get('providerID')}/{bound.get('id')}" != f"{provider}/{model_id}":
        sys.exit(f"{name} model is {bound!r}, expected {reference!r}")
    if bound.get("variant") != variant:
        sys.exit(f"{name} model variant is {bound.get('variant')!r}, expected {variant!r}")
built = agents.get("build", {}).get("model", {})
if built.get("variant") != "max":
    sys.exit("the built-in build agent does not use the max variant")

def has(agent, action, resource, effect):
    return any(
        r.get("action") == action and r.get("resource") == resource and r.get("effect") == effect
        for r in agent.get("permissions", [])
    )

read_only = ("planner", "verifier", "researcher", "test-runner")
for name in expected:
    if name == "orchestrator":
        continue
    if not has(agents[name], "subagent", "*", "deny"):
        sys.exit(f"{name} does not deny subagent spawning")
for name in read_only:
    if not has(agents[name], "edit", "*", "deny"):
        sys.exit(f"{name} is not read-only")
for name in expected:
    if name == "orchestrator":
        continue
    if not has(agents["orchestrator"], "subagent", name, "allow"):
        sys.exit(f"orchestrator cannot spawn {name}")
for name in ("general", "explore"):
    if agents.get(name, {}).get("hidden") is not True:
        sys.exit(f"built-in {name} is not hidden after composition")
print("PASS: all role agents are registered with explicit ids, modes, models, max effort and depth cap")
PY

opencode api get /api/model >"$workdir/models.json" 2>"$workdir/models.err" \
    || { cat -- "$workdir/models.err" >&2; fail "opencode api get /api/model failed"; }
python3 - "$workdir/models.json" <<'PY'
import json, sys

models = json.load(open(sys.argv[1]))["data"]
for model_id in ("deepseek-v4.1-flash",):
    model = next(
        (
            m for m in models
            if m.get("providerID") == "opencode-go" and m.get("id") == model_id
        ),
        None,
    )
    if model is None:
        sys.exit(f"model opencode-go/{model_id} is not available")
    if not any(v.get("id") == "max" for v in model.get("variants", [])):
        sys.exit(f"opencode-go/{model_id} has no max variant")
print("PASS: the role model is available with the max variant")
PY

verify_stable_settings() {
    local data_dir=$1 label="stable"
    local db="$data_dir/opencode.sqlite"
    if [ ! -f "$db" ]; then
        printf 'INFO: OpenCode %s database not found at %s; skipping layout check\n' "$label" "$db"
        return 0
    fi
    local snapshot="$workdir/${label}-snapshot"
    mkdir -p "$snapshot"
    local snapshot_ok=1
    cp -f "$db" "$snapshot/opencode.sqlite" 2>/dev/null || snapshot_ok=0
    for suffix in -wal -shm; do
        if [ -f "$db$suffix" ]; then
            cp -f "$db$suffix" "$snapshot/opencode.sqlite$suffix" 2>/dev/null || snapshot_ok=0
        fi
    done
    if [ "$snapshot_ok" -ne 1 ]; then
        printf 'INFO: OpenCode %s database could not be snapshotted; close OpenCode %s and re-run\n' "$label" "$label"
        return 0
    fi
    python3 - "$snapshot/opencode.sqlite" "$setup/rune-settings.json" "$label" <<'PY'
import json, sqlite3, sys

path, settings_path, label = sys.argv[1], sys.argv[2], sys.argv[3]

try:
    connection = sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=10)
    row = connection.execute(
        "SELECT value FROM state WHERE name = ? AND key = ?",
        ("opencode.global.dat", "settings.v3"),
    ).fetchone()
except sqlite3.DatabaseError as error:
    print(f"INFO: OpenCode {label} settings unreadable ({error}); close OpenCode {label} and re-run")
    sys.exit(0)
if row is None:
    sys.exit(f"OpenCode {label} settings.v3 is missing from the database")
settings = json.loads(row[0])
updates = json.loads(open(settings_path).read())
navigation = settings.get("navigation")
if not isinstance(navigation, dict):
    sys.exit(f"OpenCode {label} navigation settings are missing")
obsolete = (
    "experimentalEnabled",
    "seeded",
    "show",
    "showDays",
    "tabPosition",
    "autoArchive",
    "archived",
    "runningAtBottom",
)
stale = [key for key in obsolete if key in navigation]
if stale:
    sys.exit(
        f"OpenCode {label} navigation has obsolete keys ({', '.join(stale)}); "
        f"close OpenCode {label} and re-run install.sh --setup"
    )

def check(target, wanted, path=""):
    for key, value in wanted.items():
        name = f"{path}.{key}" if path else key
        if isinstance(value, dict):
            if not isinstance(target.get(key), dict):
                sys.exit(f"OpenCode {label} setting {name} is missing")
            check(target[key], value, name)
        elif target.get(key) != value:
            sys.exit(f"OpenCode {label} setting {name} is {target.get(key)!r}, expected {value!r}")

check(settings, updates)
print(f"PASS: OpenCode {label} v2.6.4 navigation layout is applied")
PY
}

rune_stable_data=${RUNE_STABLE_DATA_HOME:-"${XDG_DATA_HOME:-$HOME/.local/share}/rune-opencode.stable"}
verify_stable_settings "$rune_stable_data"

if [ "$smoke" -eq 1 ]; then
    verifier_ref=$(awk -F': ' '/^model:/{print $2; exit}' "$setup/agents/verifier.md")
    started_at=$(date +%s%3N)
    opencode run --agent orchestrator \
        "Use the verifier subagent to confirm that 2+2=4. Report only its verdict." \
        >/dev/null 2>"$workdir/smoke.err" \
        || { cat -- "$workdir/smoke.err" >&2; fail "smoke run failed"; }
    opencode api get /api/session >"$workdir/sessions.json" 2>/dev/null \
        || fail "opencode api get /api/session failed"
    python3 - "$workdir/sessions.json" "$started_at" "$verifier_ref" <<'PY'
import json, sys

started_at = int(sys.argv[2])
provider, rest = sys.argv[3].split("/", 1)
model_id, _, variant = rest.partition("#")
sessions = json.load(open(sys.argv[1]))["data"]
fresh = lambda s: (s.get("time") or {}).get("created", 0) >= started_at
child = next(
    (
        s for s in sessions
        if s.get("agent") == "verifier" and s.get("parentID") and fresh(s)
    ),
    None,
)
if child is None:
    sys.exit("the smoke run did not create a fresh verifier child session")
model = child.get("model") or {}
if model.get("providerID") != provider or model.get("id") != model_id or model.get("variant") != variant:
    sys.exit(f"verifier child used {model!r}, expected {sys.argv[3]}")
print(f"PASS: the orchestrator spawned a fresh verifier child on {sys.argv[3]}")
PY
fi