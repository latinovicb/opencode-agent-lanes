#!/usr/bin/env bash
# Copy the lane setup into the OpenCode config home.
#
# The live files are copies, not symlinks: after editing this repo, run this
# script again. Existing destinations are removed first so a symlink is
# replaced instead of written through.
#
# Usage: ./install.sh [--dry-run]
set -euo pipefail

setup=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
dest=${OPENCODE_CONFIG_HOME:-"$HOME/.config/opencode"}
dry=0

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

case "${1:-}" in
    --dry-run) dry=1 ;;
    -h|--help) usage; exit 0 ;;
    "") ;;
    *) usage >&2; echo "install: unknown argument: $1" >&2; exit 2 ;;
esac

put() {
    local src=$1 dst=$2
    [ -f "$src" ] || { echo "install: missing source: $src" >&2; exit 1; }
    if [ "$dry" -eq 1 ]; then
        printf 'would install %s\n' "$dst"
        return 0
    fi
    mkdir -p -- "$(dirname -- "$dst")"
    rm -f -- "$dst"
    cp -f -- "$src" "$dst"
}

put "$setup/AGENTS.md" "$dest/AGENTS.md"
put "$setup/opencode.jsonc" "$dest/opencode.jsonc"
for f in "$setup"/agents/*.md; do
    put "$f" "$dest/agents/$(basename -- "$f")"
done

if [ "$dry" -eq 0 ]; then
    for f in "$dest"/agents/*.md; do
        [ -e "$setup/agents/$(basename -- "$f")" ] \
            || printf 'warning: stale agent %s (not in %s)\n' "$f" "$setup/agents" >&2
    done
    printf 'installed %s\n' "$dest"
fi