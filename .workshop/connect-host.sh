#!/bin/bash

set -euo pipefail

usage() {
    cat <<EOF
Usage: $0 [--opencode | --opencode-providers [PROVIDER]]
Attach host Steam directories read-only. OpenCode setup is opt-in:
  --opencode             Copy host OpenCode settings.
  --opencode-providers   Also copy saved credentials (all if no provider is given).
EOF
}

mode=${1-}
if (( $# )); then
    case $mode in
        -h|--help) usage; exit 0 ;;
        --opencode) (( $# == 1 )) || { usage >&2; exit 2; } ;;
        --opencode-providers)
            if (( $# > 2 )) || [[ $# == 2 && ( -z $2 || $2 == -* ) ]]; then
                usage >&2
                exit 2
            fi
            ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
fi

if ! command -v yq >/dev/null; then
    echo 'This script needs yq to read the mount paths from workshop info.' >&2
    exit 1
fi

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
info=$(workshop info dev)

project_id=$(cat .workshop.lock)
if [[ ! "$project_id" =~ ^[a-f0-9]{8}$ ]]; then
    echo "Invalid Workshop project ID" >&2
    exit 1
fi
mount_dir="${XDG_DATA_HOME:-$HOME/.local/share}/workshop/id/$project_id/dev/mount"

mount_source() {
    local source
    source=$(yq -r ".sdks[\"$1\"].mounts[\"$2\"][\"host-source\"]" <<< "$info") || return
    if [[ $source == \~/* ]]; then
        source="$HOME/${source:2}"
    fi
    printf '%s\n' "$source"
}

mount_steam() {
    local plug=$1
    local source=$2
    local current
    local backing="$mount_dir/snapcraft/$plug"
    if [[ ! -d "$source" ]]; then
        printf 'Skipping missing host directory: %s\n' "$source" >&2
        return
    fi
    current=$(mount_source snapcraft "$plug")
    [[ $current != "$source" ]] || return 0
    if [[ $current != "$backing" ]]; then
        printf 'Unexpected mount source for snapcraft:%s; check workshop info dev.\n' "$plug" >&2
        return 1
    fi
    # Remount can rename the old source over an empty host directory. Removing
    # the placeholder first triggers Workshop's "using existing directory" warning.
    if [[ -e "$backing" || -L "$backing" ]]; then
        rmdir -- "$backing"
    fi
    workshop remount "dev/snapcraft:$plug" "$source"
}

require_opencode_mount() {
    local plug=$1
    if [[ $(mount_source opencode "$plug") != "$mount_dir/opencode/$plug" ]]; then
        printf 'OpenCode must use its workshop-owned %s mount.\n' "$plug" >&2
        exit 1
    fi
}

copy_config() (
    config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
    [[ -d "$config_dir" ]] || return 0

    files=()
    for entry in opencode.json opencode.jsonc cli.json AGENTS.md agents commands instructions plugins skills themes; do
        if [[ -e "$config_dir/$entry" || -L "$config_dir/$entry" ]]; then
            files+=("$entry")
        fi
    done
    (( ${#files[@]} )) || return 0

    archive=$(mktemp)
    trap 'rm -f -- "$archive"' EXIT
    tar -chf "$archive" -C "$config_dir" -- "${files[@]}"
    workshop exec -I dev -- tar -xf - --no-overwrite-dir -C /home/workshop/.config/opencode < "$archive"
)

mount_steam steam-user "$HOME/snap/steam"
mount_steam steam-data /var/snap/steam
mount_steam steam-snap /snap/steam
mount_steam gaming-graphics /snap/gaming-graphics-core26

[[ -n $mode ]] || exit 0

require_opencode_mount opencode-config
if [[ $mode == --opencode-providers ]]; then
    require_opencode_mount opencode-data
    if ! command -v opencode >/dev/null; then
        echo 'Install OpenCode on the host before copying provider connections.' >&2
        exit 1
    fi
fi
if [[ $(yq -r '.status' <<< "$info") == stopped ]]; then
    workshop start dev
fi
copy_config

if [[ $mode == --opencode-providers ]]; then
    # Do not expose credentials in CLI diagnostics.
    if ! opencode auth export --standalone "$@" 2>/dev/null |
        workshop exec -I dev -- opencode auth import --standalone >/dev/null 2>&1; then
        echo 'Could not copy OpenCode provider connections. Check the host and Workshop with opencode auth list --standalone.' >&2
        exit 1
    fi
fi
