#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail

setdir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
setname=${setdir##*/}
mame=${MAME_BINARY:-/Users/andreabogazzi/Emus/mame0276-arm64/mame}
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
output="$setdir/scenes"
manual=0
replace=0
frames=()

usage() {
    cat <<'HELP'
Usage: mamedump.sh [--output DIR] [--replace] [FRAME ...]
       mamedump.sh [--output DIR] [--replace] --manual
Default frames: 300 through 6000 in steps of 300.
Press backslash (\) for manual capture.
MAME_BINARY selects the MAME 0.282 executable. MAME_ROMPATH selects the ROM directory.
BACKFI_VIEW=right selects the right display for the PNG. The dump contains both views.
HELP
}

while (( $# )); do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        --manual) manual=1; shift ;;
        --replace) replace=1; shift ;;
        --output) output=${2:?Missing output directory}; shift 2 ;;
        *)
            [[ "$1" =~ ^[0-9]{1,7}$ ]] && (( 10#$1 > 0 )) || { usage >&2; exit 2; }
            frames+=("$((10#$1))")
            shift ;;
    esac
done
if (( manual && ${#frames[@]} )); then
    usage >&2
    exit 2
fi

[[ -x "$mame" ]] || { echo "Set MAME_BINARY to your MAME 0.282 executable" >&2; exit 1; }
version=$("$mame" -help)
version=${version%%$'\n'*}
[[ "$version" == "MAME v0.282 "* ]] || { echo "Expected MAME 0.282, got $version" >&2; exit 1; }

core=$(cd -- "$setdir/../.." && pwd -P)
mem_hash=$(shasum -a 256 "$core/cfg/mem.yaml")
mmr_hash=$(shasum -a 256 "$core/cfg/mmr.yaml")
shared_mmr_hash=$(shasum -a 256 "$core/../cninja/cfg/mmr.yaml")
if [[ ${mem_hash%% *} != b64329b1109a82d336b55176a520c7cd376f600b3c4675097e390c11325b6978 ||
      ${mmr_hash%% *} != dbf8b296a749704727b421a82dff6d17feb12d100b739ad7e5731816888568dd ||
      ${shared_mmr_hash%% *} != 2e7469ed885d2e0be7f3c46c5333f778930915ed62edae882d3a47dc22b435d4 ]]; then
    echo "The capture layout changed in cfg/mem.yaml or cfg/mmr.yaml" >&2
    exit 1
fi

mkdir -p "$output" "$setdir/scratch/mamedump"
output=$(cd -- "$output" && pwd -P)
work=$(mktemp -d "$setdir/scratch/mamedump/run.XXXXXX")
settings="$work/settings"
mkdir "$settings"
export MAMEDUMP_OUTPUT="$output" MAMEDUMP_WORK="$work" MAMEDUMP_REPLACE="$replace"
unset MAMEDUMP_FRAMES
printf '%s\n%s\n' "$version" "$mame" >"$work/session.log"

args=("$setname" -rompath "$rompath" -noreadconfig -inipath "$settings" -homepath "$settings"
    -cfg_directory "$settings" -nvram_directory "$settings" -snapshot_directory "$settings"
    -video soft -window -skip_gameinfo -snapview native -nosnapbilinear -noautoframeskip -frameskip 0
    -autoboot_script "$setdir/mamedump.lua" -autoboot_delay 0)
if (( manual )); then
    printf 'Press backslash to capture scenes in %s\n' "$output"
    exec "$mame" "${args[@]}"
fi

if (( ${#frames[@]} == 0 )); then
    for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
fi
selected=$(printf '%s\n' "${frames[@]}" | sort -nu)
for frame in $selected; do
    if [[ -e "$output/$frame" && "$replace" == 0 ]]; then
        echo "Scene already exists: $output/$frame. Use --replace to capture it again." >&2
        exit 1
    fi
done
last=${selected##*$'\n'}
export MAMEDUMP_FRAMES="$selected" SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
printf '%s\n' "$selected" >"$work/frames.txt"
if ! "$mame" "${args[@]}" -sound none -nothrottle -seconds_to_run "$((last/60+8))" >"$work/mame.log" 2>&1; then
    echo "MAME failed. See $work/mame.log" >&2
    exit 1
fi
for frame in $selected; do
    scene="$output/$frame"
    if ! grep -q "MAMEDUMP_OK frame=$frame bytes=36864 mmr=44" "$work/mame.log" ||
        [[ ! -s "$scene/screen.png" || ! -f "$scene/dump.bin" || ! -f "$scene/mmr.bin" ||
           $(wc -c < "$scene/dump.bin") -ne 36864 || $(wc -c < "$scene/mmr.bin") -ne 44 ]]; then
        echo "Capture failed at frame $frame. See $work/mame.log" >&2
        exit 1
    fi
    printf 'Captured %s\n' "$scene"
done
