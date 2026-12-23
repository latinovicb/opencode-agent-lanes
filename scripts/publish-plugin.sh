#!/usr/bin/env bash
# Stage the runtime plugin plus the repository docs and publish them to npm.
#
# The root package.json is the package manifest and single version source, so
# the package is installable with `opencode plugin add`. The runtime plugin
# lives in plugin/; staging mirrors the repository layout.
#
# Usage: ./scripts/publish-plugin.sh [--dry-run] [--tag TAG]
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$repo"

dry=0
tag=latest

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=1; shift ;;
        --tag) tag=${2:?--tag needs a value}; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; printf 'publish-plugin: unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

for file in package.json plugin/init.js plugin/plugin.toml plugin/server.mjs plugin/legacy-config.mjs \
    plugin/lane-policy.mjs plugin/lane-agents.mjs README.md SPEC.md CHANGELOG.md LICENSE; do
    [ -f "$file" ] || { printf 'publish-plugin: missing %s\n' "$file" >&2; exit 1; }
done

version=$(python3 - <<'PY'
import json
import pathlib
import sys
import tomllib

package = json.loads(pathlib.Path("package.json").read_text())
manifest = tomllib.loads(pathlib.Path("plugin/plugin.toml").read_text())

required = (
    "name",
    "version",
    "description",
    "license",
    "homepage",
    "repository",
    "bugs",
    "keywords",
    "files",
    "exports",
    "publishConfig",
)
missing = [key for key in required if key not in package]
if missing:
    sys.exit(f"publish-plugin: package.json missing required fields: {', '.join(missing)}")
if package["name"] != "opencode-agent-lanes" or manifest.get("id") != "opencode-agent-lanes":
    sys.exit("publish-plugin: package and plugin ids must be opencode-agent-lanes")
version = package["version"]
if version != manifest.get("version"):
    sys.exit(
        f"publish-plugin: package.json version {version!r} does not match "
        f"plugin/plugin.toml version {manifest.get('version')!r}"
    )
exports = package["exports"]
if exports.get(".") != "./plugin/server.mjs":
    sys.exit("publish-plugin: package.json exports must map . to ./plugin/server.mjs")
if exports.get("./gui-experimental") != "./plugin/plugin.toml":
    sys.exit("publish-plugin: package.json exports must map ./gui-experimental to ./plugin/plugin.toml")
for target in exports.values():
    if not pathlib.Path(target).is_file():
        sys.exit(f"publish-plugin: package.json export target is missing: {target}")
for entry in package["files"]:
    if not pathlib.Path(entry).is_file():
        sys.exit(f"publish-plugin: package.json files entry is missing: {entry}")
if package.get("publishConfig", {}).get("access") != "public":
    sys.exit("publish-plugin: package.json publishConfig.access must be public")
print(version)
PY
)
[ -n "$version" ] || { printf 'publish-plugin: no version in package.json\n' >&2; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

mkdir -p "$stage/plugin"
cp package.json README.md SPEC.md CHANGELOG.md LICENSE "$stage/"
cp plugin/plugin.toml plugin/init.js plugin/server.mjs plugin/legacy-config.mjs plugin/lane-policy.mjs plugin/lane-agents.mjs "$stage/plugin/"

printf 'staged opencode-agent-lanes@%s in %s\n' "$version" "$stage"
if [ "$dry" -eq 1 ]; then
    (cd "$stage" && npm pack --dry-run)
else
    (cd "$stage" && npm publish --access public --tag "$tag")
fi
