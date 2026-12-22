#!/usr/bin/env bash
# Copy the lane setup into the OpenCode config home without clobbering user files.
#
# Missing files are copied and identical regular files are left alone. Existing
# differing files, symlinks (including broken ones) and directories are kept by
# default. --force backs up a differing file or symlink to
# <path>.bak.<timestamp> (with -1, -2 suffixes on collision) and then copies;
# directories are never replaced. Extra agent files are always kept.
#
# Usage: ./install.sh [--dry-run] [--force]
set -euo pipefail

setup=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
dest=${OPENCODE_CONFIG_HOME:-"$HOME/.config/opencode"}
dry=0
force=0
installed=0
unchanged=0
skipped=0

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=1; shift ;;
        --force) force=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; printf 'install: unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

backup_path() {
    local dst=$1 base suffix
    base="$dst.bak.$(date +%Y%m%d%H%M%S)"
    if [ ! -e "$base" ] && [ ! -L "$base" ]; then
        printf '%s\n' "$base"
        return 0
    fi
    suffix=1
    while [ -e "$base-$suffix" ] || [ -L "$base-$suffix" ]; do
        suffix=$((suffix + 1))
    done
    printf '%s\n' "$base-$suffix"
}

put() {
    local src=$1 dst=$2 backup
    [ -f "$src" ] || { printf 'install: missing source: %s\n' "$src" >&2; exit 1; }

    if [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
        if [ "$dry" -eq 1 ]; then
            printf 'would install %s\n' "$dst"
        else
            mkdir -p -- "$(dirname -- "$dst")"
            cp -- "$src" "$dst"
            printf 'installed %s\n' "$dst"
        fi
        installed=$((installed + 1))
        return 0
    fi

    if [ ! -L "$dst" ] && [ -f "$dst" ] && cmp -s -- "$src" "$dst"; then
        if [ "$dry" -eq 1 ]; then
            printf 'would leave %s (identical)\n' "$dst"
        else
            printf 'unchanged %s\n' "$dst"
        fi
        unchanged=$((unchanged + 1))
        return 0
    fi

    if [ -d "$dst" ] && [ ! -L "$dst" ]; then
        if [ "$force" -eq 1 ]; then
            printf 'install: refusing to replace directory %s\n' "$dst" >&2
            exit 1
        fi
        if [ "$dry" -eq 1 ]; then
            printf 'would skip %s (exists and is a directory)\n' "$dst"
        else
            printf 'skipped %s (exists and is a directory)\n' "$dst"
        fi
        skipped=$((skipped + 1))
        return 0
    fi

    if [ "$force" -eq 0 ]; then
        if [ "$dry" -eq 1 ]; then
            printf 'would skip %s (exists and differs; use --force to replace)\n' "$dst"
        else
            printf 'skipped %s (exists and differs; use --force to replace)\n' "$dst"
        fi
        skipped=$((skipped + 1))
        return 0
    fi

    backup=$(backup_path "$dst")
    if [ "$dry" -eq 1 ]; then
        printf 'would back up %s -> %s and install %s\n' "$dst" "$backup" "$dst"
    else
        mv -- "$dst" "$backup"
        printf 'backed up %s -> %s\n' "$dst" "$backup"
        cp -- "$src" "$dst"
        printf 'installed %s\n' "$dst"
    fi
    installed=$((installed + 1))
}

put "$setup/AGENTS.md" "$dest/AGENTS.md"
put "$setup/opencode.jsonc" "$dest/opencode.jsonc"
for f in "$setup"/agents/*.md; do
    put "$f" "$dest/agents/$(basename -- "$f")"
done

for f in "$dest"/agents/*.md; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    [ -e "$setup/agents/$(basename -- "$f")" ] \
        || printf 'keeping existing agent %s (not in %s)\n' "$f" "$setup/agents"
done

printf 'installed %d, unchanged %d, skipped %d in %s\n' \
    "$installed" "$unchanged" "$skipped" "$dest"
if [ "$skipped" -gt 0 ]; then
    printf 'note: existing files kept; use --force to back up and replace\n'
fi
