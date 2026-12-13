#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 12-12-2026

set -euo pipefail

setdir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
mame=${MAME_BINARY:-"$HOME/Emus/mame0276-arm64/mame"}
rompath=${MAME_ROMPATH:-'/Volumes/home/roms/MAME 0.270 ROMs (split)'}
output="$setdir/scenes"
manual=0
replace=0
frames=()

usage() {
    cat <<'HELP'
Usage: mamedump.sh [--output DIR] [--replace] [FRAME ...]
       mamedump.sh --manual [--output DIR] [--replace]
No frames captures 300 through 6000 in steps of 300.
Press backslash for a manual capture. MAME_BINARY and MAME_ROMPATH override the local defaults.
HELP
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --manual) manual=1; shift ;;
        --replace) replace=1; shift ;;
        --output) output=${2:?Missing output directory}; shift 2 ;;
        *)
            if [[ ! "$1" =~ ^[0-9]{1,8}$ ]] || (( 10#$1 == 0 )); then
                usage >&2
                exit 2
            fi
            frames+=("$((10#$1))")
            shift ;;
    esac
done
if [[ $manual == 1 && ${#frames[@]} -ne 0 ]]; then
    printf 'Use either frame numbers or --manual\n' >&2
    exit 2
fi
if [[ ! -x "$mame" ]]; then
    printf 'Set MAME_BINARY to a MAME 0.282 executable\n' >&2
    exit 1
fi
version=$("$mame" -help)
version=${version%%$'\n'*}
if [[ "$version" != 'MAME v0.282 '* ]]; then
    printf 'Expected MAME 0.282, got %s\n' "$version" >&2
    exit 1
fi

mkdir -p -- "$output" "$setdir/scratch/mamedump"
output=$(cd -- "$output" && pwd -P)
work=$(mktemp -d "$setdir/scratch/mamedump/run.XXXXXXXX")
settings="$work/settings"
mkdir -- "$settings"
printf '%s\n%s\nROM path %s\n' "$version" "$mame" "$rompath" > "$work/session.log"
export TOPSPE_DUMP_OUTPUT="$output" TOPSPE_DUMP_WORK="$work" TOPSPE_DUMP_REPLACE="$replace"
unset TOPSPE_DUMP_FRAME
common=(topspeed -rompath "$rompath" -noreadconfig
    -cfg_directory "$settings" -nvram_directory "$settings" -snapshot_directory "$settings"
    -skip_gameinfo -snapview native -nosnapbilinear -frameskip 0
    -autoboot_delay 0 -autoboot_script "$setdir/mamedump.lua")
if [[ $manual == 1 ]]; then
    printf 'Press backslash to capture. Scenes will appear in %s\n' "$output"
    exec "$mame" "${common[@]}" -window
fi

if [[ ${#frames[@]} -eq 0 ]]; then
    for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
fi
selected=$(printf '%s\n' "${frames[@]}" | sort -nu)
for frame in $selected; do
    if [[ -e "$output/$frame" && $replace != 1 ]]; then
        printf '%s already exists. Use --replace to replace it.\n' "$output/$frame" >&2
        exit 1
    fi
done
export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
for frame in $selected; do
    export TOPSPE_DUMP_FRAME="$frame"
    if ! "$mame" "${common[@]}" -video none -sound none -nothrottle \
        -seconds_to_run "$((frame/59+5))" > "$work/$frame.log" 2>&1 ||
        ! grep -q "^MAMEDUMP_OK frame=$frame " "$work/$frame.log"; then
        printf 'Capture failed at frame %s. See %s/%s.log\n' "$frame" "$work" "$frame" >&2
        exit 1
    fi
    printf 'Captured %s/%s\n' "$output" "$frame"
done
printf 'Capture logs in %s\n' "$work"
