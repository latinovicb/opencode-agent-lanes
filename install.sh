#!/usr/bin/env bash
# OpenCode Agent Lanes: link the plugin and/or deploy the reference setup.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
data=${RUNE_DATA_HOME:-"${XDG_DATA_HOME:-$HOME/.local/share}/rune-opencode"}
do_plugin=0
do_setup=0

usage() {
    cat <<'EOF'
Usage: ./install.sh --plugin | --setup | --all

  --plugin   Link plugin/ into Rune's user plugin folder.
  --setup    Copy setup/opencode/ into ~/.config/opencode.
  --all      Do both.

At least one action is required.
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --plugin) do_plugin=1; shift ;;
        --setup) do_setup=1; shift ;;
        --all) do_plugin=1; do_setup=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

if [ "$do_plugin" -eq 0 ] && [ "$do_setup" -eq 0 ]; then
    usage >&2
    printf 'one of --plugin, --setup or --all is required\n' >&2
    exit 2
fi

if [ "$do_setup" -eq 1 ]; then
    printf -- '── setup/opencode\n'
    "$repo/setup/opencode/install.sh"
fi

if [ "$do_plugin" -eq 1 ]; then
    printf -- '── plugin\n'
    target="$data/plugins/opencode-agent-lanes"
    source="$repo/plugin"

    mkdir -p "$data/plugins"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
        mv -- "$target" "$target.bak.$(date +%Y%m%d%H%M%S)"
    fi
    ln -sfn -- "$source" "$target"
    printf 'linked %s -> %s\n' "$target" "$source"
    printf 'restart Rune and approve OpenCode Agent Lanes under Settings -> Extensions -> Plugins\n'
fi
