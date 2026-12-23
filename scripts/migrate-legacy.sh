#!/usr/bin/env bash
# Archive legacy reference setup copies and old Rune plugin symlinks.
#
# Only exact historical reference AGENTS.md / agents/*.md / opencode.jsonc
# copies and plugin symlinks are moved; custom files and extra agents stay put.
# Items go under $config_home/legacy/<timestamp>/ preserving relative paths.
#
# Usage: ./scripts/migrate-legacy.sh [--dry-run]
set -euo pipefail

dry=0

usage() {
    sed -n '2,/^set -euo pipefail$/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) dry=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; printf 'migrate-legacy: unknown argument: %s\n' "$1" >&2; exit 2 ;;
    esac
done

config_home=${OPENCODE_CONFIG_HOME:-"$HOME/.config/opencode"}
data_home=${XDG_DATA_HOME:-"$HOME/.local/share"}
stable_data=${RUNE_STABLE_DATA_HOME:-"$data_home/rune-opencode.stable"}
nonstable_data="$data_home/rune-opencode"

legacy_agents_hash() {
    case "$1" in
        12bb4c237dd81a5624da9c4bed305001576650bd3c312229d73ecfd5e5fd1753|\
        6621d2d3babccd56fba48ca2d6d7514973da4052501ebe0f02e6d09acf62b7ce|\
        78c43f757292b4010b624a423e5ad83ec42234aaf9713a97dd09f1a95ba3189b|\
        dc75f4d61522be3ceb04fe723b5600741fb72765ad28d3f9a9852453a9d087f0|\
        e1b346747cabed2b6dc68b7450152580cb841139f7323091515416b680eb2e9c|\
        e3d6db0ac8e1cdb1242936b96923051820917d582b9b6e7270d9d9ea0d35a275|\
        e61b28db46046a3b05098c0b8b058e182751af372da1618da883907bfb0575dd)
            return 0 ;;
        *) return 1 ;;
    esac
}

legacy_agent_file_hash() {
    case "$1" in
        4212f5ad1d70d396f7cff27529ddb3116701ba6ebcaafbca9ba6d9e34ce2dc06|\
        56459a66d9aa8d0c28ea160707c029f160359ed0bbf66c8e4502a67fdb4b8653|\
        bf2c947900175700d871c32f78b38c65402b85d7b963f41363c2b7e74f8a1673|\
        bfa0282d08e6e86fe57b2df7040dd2b53502c07d9966e8e0a7534d6755e3e37a|\
        c564c2c7b6d0e7ccfe752486dff43d00e0fd2c9b6101c4e95f5e5b0deb1793f7|\
        ff4566695e9139d659b01a2d506f4c2111212a7e14c55532d72cd4415a5884e6|\
        50f6dbabaf0e28c2e555892b2e648e35b1bb1b88f15001e749a1422f559c53ae|\
        20bef7f30eec66f8681a9d331e803591d2421237ee6190dae39b0be2fa6bb4b9|\
        5d145953ff72f41d76a3aa86c6e7720adee9586e14ea6d2becc26262e3f5a5e7|\
        b49dffc30f07cb10786ea6692650a6f8a3934a74912237a007b8ef49eb54983d|\
        55821330c44c6ecd7581dab4cf4b7899be0ef4b778eb5cd2a8e5c340d2934559|\
        753ee72f3683d3facc223e938c4f3849730c4bc32eb9cae9716e942c5830f876|\
        e4583804eb23f1671cdf9768440530d1dacb1848d64a5a1fb23bd1b71e127bee|\
        77c9e7ed8138c1ddef47006e8c7986306736ee5abdbed6b31a4caea2eff661bf|\
        fc332c8eaf1b0ba63ec6b755e244784c5d361ea6352082500ec9d4db84c9a061|\
        bd408976638282676f86e18f7b5d1a8f1db785feef4a074c25230568a36b5e60|\
        c10a4891a48bf164cc597886d8134acc8474344b47324040fa0bc500059c37df|\
        aabfed139ceaf4921685f11f307c72d6afc170e2d05dd479c30be0bfe6bb7208|\
        ad4ffc037ccfd67f5924d87a0f1f98b800d48f04aa93d191c60ea690fd50d896|\
        402c210b538a1942b541eefc1960e0eeefa1ea96f4d47b8cee9bcdec3bae5a7c|\
        f401e04845703a9503867862b206ea8753edce747d4dc41f8f92089ff5bee71e|\
        d89d9b892be88ec5bf788ac3b1cd3c77a7755dea46da29add94070076e9b6c07|\
        eb4769e1b1a78360f8d0fc64652edcf4199ef554919a79f10d1d6cccce8ed9e0)
            return 0 ;;
        *) return 1 ;;
    esac
}

legacy_config_hash() {
    case "$1" in
        e89bcdf34f04445f18bfc058dacd43c289cfb68310d425c4e1f8e81cd7e404f4|\
        0cb304ed8e9e404b6611e444a1cf5b9a8bd99fda722450678967ed4f3f50930b|\
        6ba424ff493f37d6b78568ab11dcce5a839ba5fcb94f7aca8feaafdbbd67c5db)
            return 0 ;;
        *) return 1 ;;
    esac
}

file_hash() {
    sha256sum -- "$1" | cut -d' ' -f1
}

timestamp=$(date +%Y%m%d-%H%M%S)
archive="$config_home/legacy/$timestamp"
if [ -e "$archive" ] || [ -L "$archive" ]; then
    suffix=1
    while [ -e "$archive-$suffix" ] || [ -L "$archive-$suffix" ]; do
        suffix=$((suffix + 1))
    done
    archive="$archive-$suffix"
fi

count=0

archive_item() {
    local src=$1
    local rel=$2
    local dst="$archive/$rel"
    if [ "$dry" -eq 1 ]; then
        printf 'would archive %s -> %s\n' "$src" "$dst"
    else
        mkdir -p -- "$(dirname -- "$dst")"
        mv -- "$src" "$dst"
        printf 'archived %s -> %s\n' "$src" "$dst"
    fi
    count=$((count + 1))
}

agents_file="$config_home/AGENTS.md"
if [ -f "$agents_file" ] && [ ! -L "$agents_file" ]; then
    hash=$(file_hash "$agents_file")
    if legacy_agents_hash "$hash"; then
        archive_item "$agents_file" "AGENTS.md"
    fi
fi

for name in orchestrator planner verifier researcher implementer test-runner asset-renderer app-operator; do
    agent_file="$config_home/agents/$name.md"
    if [ -f "$agent_file" ] && [ ! -L "$agent_file" ]; then
        hash=$(file_hash "$agent_file")
        if legacy_agent_file_hash "$hash"; then
            archive_item "$agent_file" "agents/$name.md"
        fi
    fi
done

config_file="$config_home/opencode.jsonc"
if [ -f "$config_file" ] && [ ! -L "$config_file" ]; then
    hash=$(file_hash "$config_file")
    if legacy_config_hash "$hash"; then
        archive_item "$config_file" "opencode.jsonc"
    fi
fi

archive_plugin_symlink() {
    local path=$1 channel=$2 raw resolved
    [ -L "$path" ] || return 0
    raw=$(readlink -- "$path")
    resolved=$(readlink -f -- "$path" || true)
    case "$raw" in
        */opencode-agent-lanes/plugin|*/opencode-agent-lanes/plugin/)
            archive_item "$path" "rune-plugins/$channel/opencode-agent-lanes"
            return 0
            ;;
    esac
    if [ -n "$resolved" ] && [ -f "$resolved/plugin.toml" ] && [ -f "$resolved/init.js" ]; then
        archive_item "$path" "rune-plugins/$channel/opencode-agent-lanes"
    fi
}

archive_plugin_symlink "$stable_data/plugins/opencode-agent-lanes" "stable"
archive_plugin_symlink "$nonstable_data/plugins/opencode-agent-lanes" "nonstable"

if [ "$count" -eq 0 ]; then
    printf 'no legacy reference setup files or plugin symlinks found\n'
elif [ "$dry" -eq 1 ]; then
    printf 'would archive %d legacy item(s) into %s\n' "$count" "$archive"
else
    printf 'archived %d legacy item(s) into %s\n' "$count" "$archive"
fi
