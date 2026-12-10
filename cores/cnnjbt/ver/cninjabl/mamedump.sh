#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 10-12-2026

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
mame=${MAME_BINARY:-/Users/andreabogazzi/Emus/mame0276-arm64/mame}
rompath=${MAME_ROMPATH:-/Volumes/sdcard/games/mame}
output="$here/scenes"
replace=0
manual=0
frames=()

while (( $# )); do
    case "$1" in
        --output) output=${2:?Missing output directory}; shift ;;
        --manual) manual=1 ;;
        --replace) replace=1 ;;
        --help|-h)
            printf 'Usage: %s [--output DIR] [--replace] [--manual | FRAME ...]\n' "$0"
            printf 'Default frames: 300 to 6000, every 300. Manual capture: backslash.\n'
            exit 0 ;;
        *)
            [[ "$1" =~ ^[0-9]{1,6}$ ]] && (( 10#$1 > 0 )) || { echo "Invalid frame: $1" >&2; exit 2; }
            frames+=("$((10#$1))") ;;
    esac
    shift
done

[[ $("$mame" -version) == '0.282 (mame0282)' ]] || { echo 'Set MAME_BINARY to MAME 0.282.' >&2; exit 1; }
mkdir -p "$output" "$here/scratch/mamedump" "$here/reports"
output=$(cd "$output" && pwd)
work=$(mktemp -d "$here/scratch/mamedump/run.XXXXXX")
mkdir "$work/settings"
export MAMEDUMP_OUTPUT="$output" MAMEDUMP_WORK="$work" MAMEDUMP_REPLACE="$replace"
unset MAMEDUMP_FRAME
args=(cninjabl -rompath "$rompath" -noreadconfig -inipath "$work/settings" -homepath "$work/settings"
      -cfg_directory "$work/settings" -nvram_directory "$work/settings" -snapshot_directory "$work/settings"
      -video soft -window -skip_gameinfo -snapview native -nosnapbilinear -noautoframeskip -frameskip 0
      -autoboot_delay 0 -autoboot_script "$here/mamedump.lua")

if (( manual )); then
    (( ${#frames[@]} == 0 )) || { echo 'Manual capture takes no frame arguments.' >&2; exit 2; }
    exec "$mame" "${args[@]}"
fi

if (( ${#frames[@]} == 0 )); then
    for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
fi
printf 'MAME 0.282 at %s\nROM path %s\n' "$mame" "$rompath" > "$here/reports/capture.log"
for frame in $(printf '%s\n' "${frames[@]}" | sort -nu); do
    scene="$output/$frame"
    [[ ! -e "$scene" || "$replace" == 1 ]] || { echo "Scene exists: $scene" >&2; exit 1; }
    log="$work/$frame.log"
    SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy MAMEDUMP_FRAME="$frame" \
        "$mame" "${args[@]}" -sound none -nothrottle -seconds_to_run "$((frame/58+8))" > "$log" 2>&1
    if ! grep -Fxq "MAMEDUMP_OK frame=$frame bytes=34816 mmr=33" "$log" ||
        [[ ! -s "$scene/screen.png" || $(wc -c < "$scene/dump.bin") -ne 34816 || $(wc -c < "$scene/mmr.bin") -ne 33 ]]; then
        echo "Capture failed at frame $frame. See $log" >&2
        exit 1
    fi
    grep -Fx "MAMEDUMP_OK frame=$frame bytes=34816 mmr=33" "$log" >> "$here/reports/capture.log"
    printf 'Captured %s\n' "$scene"
done
