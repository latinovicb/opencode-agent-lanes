#!/usr/bin/env bash
# Stage the runtime plugin plus the repository docs and publish them to npm.
#
# The npm package is a distribution mirror of the Rune plugin folder, not an
# `opencode plugin add` package: it carries plugin.toml, init.js and the docs.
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

for file in plugin/init.js plugin/plugin.toml README.md SPEC.md CHANGELOG.md LICENSE; do
    [ -f "$file" ] || { printf 'publish-plugin: missing %s\n' "$file" >&2; exit 1; }
done

version=$(sed -n 's/^version = "\(.*\)"$/\1/p' plugin/plugin.toml)
[ -n "$version" ] || { printf 'publish-plugin: no version in plugin/plugin.toml\n' >&2; exit 1; }

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

cp plugin/init.js plugin/plugin.toml README.md SPEC.md CHANGELOG.md LICENSE "$stage/"

python3 - "$stage" "$version" <<'PY'
import json
import pathlib
import sys

stage, version = sys.argv[1], sys.argv[2]
manifest = {
    "name": "opencode-agent-lanes",
    "version": version,
    "description": (
        "OpenCode role-lane plugin: Lanes and Lane models panels, per-lane cache hit rates, "
        "compaction, and provider/model/effort switching."
    ),
    "license": "MIT",
    "homepage": "https://github.com/latinovicb/opencode-agent-lanes",
    "repository": {
        "type": "git",
        "url": "git+https://github.com/latinovicb/opencode-agent-lanes.git",
    },
    "bugs": {"url": "https://github.com/latinovicb/opencode-agent-lanes/issues"},
    "keywords": ["opencode", "opencode-plugin", "psychoscript", "subagents", "lanes"],
    "files": ["plugin.toml", "init.js", "README.md", "SPEC.md", "CHANGELOG.md", "LICENSE"],
    "exports": {"./gui-experimental": "./plugin.toml"},
    "publishConfig": {"access": "public"},
}
pathlib.Path(stage, "package.json").write_text(json.dumps(manifest, indent=2) + "\n")
PY

printf 'staged opencode-agent-lanes@%s in %s\n' "$version" "$stage"
if [ "$dry" -eq 1 ]; then
    (cd "$stage" && npm pack --dry-run)
else
    (cd "$stage" && npm publish --access public --tag "$tag")
fi
