#!/usr/bin/env bash
# Link this standalone OpenCode Agent Lanes plugin into Rune user plugin folder.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
data=${RUNE_DATA_HOME:-"${XDG_DATA_HOME:-$HOME/.local/share}/rune-opencode"}
target="$data/plugins/opencode-agent-lanes"
source="$repo/plugin"

mkdir -p "$data/plugins"
if [ -e "$target" ] && [ ! -L "$target" ]; then
    mv -- "$target" "$target.bak.$(date +%Y%m%d%H%M%S)"
fi
ln -sfn -- "$source" "$target"
printf 'linked %s -> %s\n' "$target" "$source"
printf 'restart Rune and approve OpenCode Agent Lanes under Settings -> Extensions -> Plugins\n'
