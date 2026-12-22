#!/usr/bin/env bash
# OpenCode Agent Lanes: link the plugin and/or deploy the reference setup.
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
stable_data=${RUNE_STABLE_DATA_HOME:-"${XDG_DATA_HOME:-$HOME/.local/share}/rune-opencode.stable"}
do_plugin=0
do_setup=0
do_force=0
do_migrate=0

usage() {
    cat <<'EOF'
Usage: ./install.sh --plugin | --setup | --all [--force] | --migrate-legacy

  --plugin          Link plugin/ into Rune's stable user plugin folder.
  --setup           Copy setup/opencode/ into ~/.config/opencode: install missing
                    and identical files, keep differing files and symlinks.
  --all             Do both.
  --force           With --setup or --all, back up and replace differing files
                    and symlinks (directories are never replaced).
  --migrate-legacy  Archive legacy reference setup copies and old Rune plugin
                    symlinks for the standalone plugin; keeps custom files.

At least one action is required.
EOF
}

link_plugin() {
    local channel_data=$1
    local target="$channel_data/plugins/opencode-agent-lanes"
    local source="$repo/plugin"

    mkdir -p "$channel_data/plugins"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
        mv -- "$target" "$target.bak.$(date +%Y%m%d%H%M%S)"
    fi
    ln -sfn -- "$source" "$target"
    printf 'linked %s -> %s\n' "$target" "$source"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --plugin) do_plugin=1; shift ;;
        --setup) do_setup=1; shift ;;
        --all) do_plugin=1; do_setup=1; shift ;;
        --force) do_force=1; shift ;;
        --migrate-legacy) do_migrate=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; printf 'unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

if [ "$do_migrate" -eq 1 ]; then
    if [ "$do_plugin" -eq 1 ] || [ "$do_setup" -eq 1 ] || [ "$do_force" -eq 1 ]; then
        usage >&2
        printf -- '--migrate-legacy must be used alone\n' >&2
        exit 2
    fi
    "$repo/scripts/migrate-legacy.sh"
    exit 0
fi

if [ "$do_force" -eq 1 ] && [ "$do_setup" -eq 0 ]; then
    usage >&2
    printf -- '--force requires --setup or --all\n' >&2
    exit 2
fi

if [ "$do_plugin" -eq 0 ] && [ "$do_setup" -eq 0 ]; then
    usage >&2
    printf 'one of --plugin, --setup, --all or --migrate-legacy is required\n' >&2
    exit 2
fi

if [ "$do_setup" -eq 1 ]; then
    printf -- '── setup/opencode\n'
    if [ "$do_force" -eq 1 ]; then
        "$repo/setup/opencode/install.sh" --force
    else
        "$repo/setup/opencode/install.sh"
    fi
fi

if [ "$do_plugin" -eq 1 ]; then
    printf -- '── plugin\n'
    link_plugin "$stable_data"
    printf 'restart OpenCode stable and approve OpenCode Agent Lanes under Settings -> Extensions -> Plugins\n'
fi
