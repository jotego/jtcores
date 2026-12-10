#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 10-12-2026

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
if [[ ${1:-} != --container ]]; then
    exec "$here/sim.sh" --replay "$@"
fi
shift

shopt -s nullglob
if (( $# == 0 )); then
    for dir in scenes/[0-9]*; do
        [[ -d "$dir" ]] && set -- "$@" "${dir##*/}"
    done
fi
(( $# > 0 )) || { echo 'No cninjabl scenes found.' >&2; exit 1; }
for frame in "$@"; do
    [[ "$frame" =~ ^[0-9]+$ && -s "scenes/$frame/screen.png" && -s "scenes/$frame/dump.bin" && -s "scenes/$frame/mmr.bin" ]] || {
        echo "Incomplete cninjabl scene: $frame" >&2
        exit 1
    }
done
for bank in {0..3}; do
    [[ -s "sdram_bank$bank.bin" ]] || { echo 'Run the full ROM download before replay.' >&2; exit 1; }
done

mkdir -p sim_results build
saved=$(mktemp -d build/replay.XXXXXX)
if [[ -d frames ]]; then mv frames "$saved/boot-frames"; fi
if [[ -f test.wav ]]; then mv test.wav "$saved/boot.wav"; fi
restore_boot() {
    if [[ -d frames ]]; then mv frames "$saved/replay-frames"; fi
    if [[ -d "$saved/boot-frames" ]]; then mv "$saved/boot-frames" frames; fi
    if [[ -f "$saved/boot.wav" ]]; then mv -f "$saved/boot.wav" test.wav; fi
    env -u CNNJBT_SCENE "$here/rest2bin.sh" --delete
    rm -f rest.bin
    rmdir "$saved" 2>/dev/null || true
}
trap restore_boot EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

first=1
for frame in "$@"; do
    export CNNJBT_SCENE="$PWD/scenes/$frame"
    log="sim_results/$frame.log"
    "$here/rest2bin.sh"
    if (( first )); then
        jtsim -setname cninjabl -skipROM -mist -batch -fast \
            -d NOMAIN -d NOSOUND -d SIMSCENE -video 3 -time 300 > "$log" 2>&1
        first=0
    else
        mkdir frames
        obj_dir/sim --video-limit -time 300 > "$log" 2>&1
    fi
    images=(frames/frame_*.png)
    (( ${#images[@]} > 0 )) || { echo "No PNG emitted for $frame. See $log" >&2; exit 1; }
    cp "${images[${#images[@]}-1]}" "sim_results/$frame.png"
    rm -rf frames
    printf 'Replayed %s\n' "$frame"
done
