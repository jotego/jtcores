#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026
set -euo pipefail

run_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
mame=${MAME_BINARY:-/Users/andreabogazzi/Emus/mame0276-arm64/mame}
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
manual=0
frames=()
last=0
export HRDHD_CAPTURE_REPLACE=0
for argument in "$@"; do
    case "$argument" in
        --manual) manual=1;;
        --replace) export HRDHD_CAPTURE_REPLACE=1;;
        *)
            if [[ ! $argument =~ ^[0-9]{1,9}$ ]] || ((10#$argument == 0)); then
                echo "Invalid frame or option: $argument" >&2
                exit 2
            fi
            frame=$((10#$argument))
            frames+=("$frame")
            if (( frame > last )); then last=$frame; fi
            ;;
    esac
done
if ((manual && last)); then
    echo 'Use --manual or supply frame numbers.' >&2
    exit 2
fi
version=$("$mame" -version)
if [[ $version != '0.282 (mame0282)' ]]; then
    echo "Hard Head capture requires MAME 0.282. Found $version." >&2
    exit 1
fi

mkdir -p "$run_dir/scratch"
session=$(mktemp -d "$run_dir/scratch/mame-capture.XXXXXX")
cd "$session"
options=(-rompath "$rompath" -skip_gameinfo -snapview native -nosnapbilinear
    -noautosave -frameskip 0 -cfg_directory cfg -nvram_directory nvram
    -autoboot_delay 0 -autoboot_script "$run_dir/mamedump.lua")
if ((manual)); then
    unset HRDHD_CAPTURE_FRAMES HRDHD_CAPTURE_DONE
    exec "$mame" hardhead "${options[@]}"
fi
if ((!last)); then
    for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
    last=6000
fi
export HRDHD_CAPTURE_FRAMES="${frames[*]}"
export HRDHD_CAPTURE_DONE="$session/done"
if ! SDL_VIDEODRIVER=dummy "$mame" hardhead "${options[@]}" -video none -sound none -nothrottle \
        -seconds_to_run "$((last/59+10))" > "$session/capture.log" 2>&1 ||
        [[ ! -f $HRDHD_CAPTURE_DONE ]]; then
    echo "Hard Head capture incomplete. See $session/capture.log" >&2
    exit 1
fi
cat "$session/capture.log"
echo "Hard Head scenes: $run_dir/scenes"
