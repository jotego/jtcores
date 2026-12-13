#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 13-12-2026

set -euo pipefail
set_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
mame=${MAME_BINARY:-/Users/andreabogazzi/Emus/mame0276-arm64/mame}
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
manual=0
export SCENEDUMP_ROOT="$set_dir" SCENEDUMP_REPLACE=0
frames=()
for arg in "$@"; do
    case "$arg" in
        --manual) manual=1;;
        --replace) SCENEDUMP_REPLACE=1;;
        [1-9]*) [[ "$arg" =~ ^[1-9][0-9]{0,8}$ ]] || { echo "Invalid frame: $arg" >&2; exit 2; }
                 frames+=("$arg");;
        *) echo "Invalid frame or option: $arg" >&2; exit 2;;
    esac
done
version=$("$mame" -version)
[[ "$version" == '0.282 (mame0282)' ]] || { echo "MAME 0.282 is required: $version" >&2; exit 1; }

mkdir -p "$set_dir/scratch/capture"
run_dir=$(mktemp -d "$set_dir/scratch/capture/run.XXXXXX")
cd "$run_dir"
options=(-rompath "$rompath" -skip_gameinfo -snapview native -nosnapbilinear -frameskip 0
    -cfg_directory cfg -nvram_directory nvram -autoboot_delay 0
    -autoboot_script "$set_dir/mamedump.lua")
if [[ "$manual" == 1 ]]; then
    [[ ${#frames[@]} == 0 ]] || { echo 'Manual capture takes no frame numbers.' >&2; exit 2; }
    unset SCENEDUMP_FRAMES SCENEDUMP_DONE
    exec "$mame" spcpostn "${options[@]}"
fi
if [[ ${#frames[@]} == 0 ]]; then
    for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
fi
last=0
for frame in "${frames[@]}"; do
    if (( frame > last )); then last=$frame; fi
done

export SCENEDUMP_FRAMES="${frames[*]}" SCENEDUMP_DONE="$run_dir/done"
log="$run_dir/capture.log"
if ! SDL_VIDEODRIVER=dummy "$mame" spcpostn "${options[@]}" -video none -sound none \
     -nothrottle -seconds_to_run "$((last/60+20))" > "$log" 2>&1 || [[ ! -s "$SCENEDUMP_DONE" ]]; then
    printf 'Space Position capture incomplete. See %s\n' "$log" >&2
    tail -n 15 "$log" >&2
    exit 1
fi
printf 'Space Position captures saved in %s/scenes\n' "$set_dir"
