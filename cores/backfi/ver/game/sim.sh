#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail
game_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
repo=$(cd -- "$game_dir/../../../.." && pwd -P)
image=${IMAGE:-jotego/simulator:arm64}
mode=${1:-boot}
[[ $mode == boot || $mode == replay ]] || { echo "Usage: sim.sh boot [backfire|backfirea] [frames] [cab] | replay [frame ...]" >&2; exit 2; }
if (( $# )); then shift; fi
setname=backfire
if [[ $mode == boot ]]; then
    setname=${1:-backfire}
    [[ $setname == backfire || $setname == backfirea ]]
    limit=${2:-400}
    [[ $limit =~ ^[1-9][0-9]*$ ]]
    cab=${3:-}
    if [[ -n $cab ]]; then
        cab="$(cd -- "$(dirname -- "$cab")" && pwd -P)/$(basename -- "$cab")"
        [[ $cab == "$repo/"* && -f $cab ]]
        cab="/jtcores/${cab#"$repo/"}"
    fi
else
    limit=3
    cab=
fi

rom="$repo/rom/$setname.rom"
[[ -s $rom ]] || { echo "Missing $rom. Generate it with jtframe mra backfi." >&2; exit 1; }
run="$repo/cores/backfi/ver/$setname"
mkdir -p "$run"
view=${BACKFI_VIEW:-left}
replay_root="$run"
if [[ $mode == replay ]]; then
    [[ $view == left || $view == right ]] || { echo "BACKFI_VIEW must be left or right" >&2; exit 2; }
    replay_root=$(cd -- "$run/${BACKFI_REPLAY_DIR:-.}" && pwd -P)
    [[ $replay_root == "$run" || $replay_root == "$run/"* ]] ||
        { echo "BACKFI_REPLAY_DIR must be inside the set directory" >&2; exit 2; }
fi
container=(
    docker run --rm --pull=never
    -v "$repo:/jtcores"
    -e "BACKFI_SET=$setname" -e "BACKFI_MODE=$mode" -e "BACKFI_LIMIT=$limit" -e "BACKFI_CAB=$cab"
    -e "BACKFI_VIEW=$view" -e "BACKFI_REPLAY_ROOT=/jtcores/${replay_root#"$repo/"}"
    -w "/jtcores/cores/backfi/ver/$setname"
)

if [[ $mode == replay ]]; then
    if (( $# == 0 )); then
        frames=()
        for ((frame=300; frame<=6000; frame+=300)); do frames+=("$frame"); done
        set -- "${frames[@]}"
    fi
    for frame in "$@"; do
        [[ $frame =~ ^[1-9][0-9]*$ && -f $replay_root/scenes/$frame/mmr.bin && -f $replay_root/scenes/$frame/dump.bin ]] ||
            { echo "Missing capture for scene $frame" >&2; exit 1; }
    done
    mkdir -p "$replay_root/sim_results"
fi
docker image inspect "$image" >/dev/null
"${container[@]}" -e "BACKFI_FRAMES=$*" "$image" -c '
    set -e
    unset VERILATOR_ROOT
    export JTROOT=/jtcores JTFRAME=/jtcores/modules/jtframe MODULES=/jtcores/modules
    export CORES=/jtcores/cores JTBIN=/jtcores/release RLS=/jtcores/release
    export ROM=/jtcores/rom MRA=/jtcores/release/mra
    export PATH="$PWD/bin:$JTFRAME/bin:$PATH:."
    for f in "$CORES/osman"/hdl/deco56*.hex; do ln -sf "$f" "${f##*/}"; done
    ln -sfn "$CORES/osman/hdl/amber" amber
    ln -sf "$CORES/osman/hdl/deco_consts.vh" deco_consts.vh
    args=(-setname "$BACKFI_SET" -skipROM -mister -u JTFRAME_180SHIFT -video "$BACKFI_LIMIT" -batch -fast)
    if [[ $BACKFI_MODE == boot ]]; then
        if [[ -n $BACKFI_CAB ]]; then args+=("$BACKFI_CAB"); fi
        factory="$ROM/${BACKFI_SET^^}.RAM"
        if [[ ! -e nvram.bin && -f $factory ]]; then ln -sfn "$factory" nvram.bin; fi
        jtsim "${args[@]}" -load -d BACKFI_BOOT_TRACE >boot.log 2>&1 || { tail -60 boot.log; exit 1; }
        tail -8 boot.log
        exit
    fi
    jtutil sdram "$BACKFI_SET" -t mister -u JTFRAME_180SHIFT >replay-preload.log 2>&1 ||
        { cat replay-preload.log; exit 1; }
    if [[ $BACKFI_VIEW == right ]]; then args+=(-d BACKFI_RIGHT); fi
    if [[ -s boot.log && -d frames ]]; then
        mkdir -p build
        saved=$(mktemp -d build/boot-output.XXXXXX)
        restore_boot() {
            for output in "$saved"/*; do
                rm -rf -- "${output##*/}"
                mv -- "$output" .
            done
            rmdir "$saved"
        }
        trap restore_boot EXIT
        for output in frames test.wav test.mp4 test.fst dump.bin framerate; do
            if [[ -e $output ]]; then mv -- "$output" "$saved/"; fi
        done
    fi
    first=1
    for scene in $BACKFI_FRAMES; do
        log="$BACKFI_REPLAY_ROOT/sim_results/$scene.log"
        export BACKFI_SCENE="$BACKFI_REPLAY_ROOT/scenes/$scene"
        if (( first )); then
            jtsim "${args[@]}" -d NOMAIN -d NOSOUND -d SIMSCENE >"$log" 2>&1 ||
                { tail -60 "$log"; exit 1; }
            first=0
        else
            ../game/rest2bin.sh "$BACKFI_SCENE"
            rm -rf frames
            mkdir frames
            obj_dir/sim --video-limit -time 1000 >"$log" 2>&1 ||
                { tail -60 "$log"; exit 1; }
        fi
        for binding in "16 bytes from offset 0" "16 bytes from offset 16" "4 bytes from offset 32" \
                       "4 bytes from offset 36" "4 bytes from offset 40"; do
            grep -q "$binding" "$log" || { echo "Missing $binding in $log" >&2; exit 1; }
        done
        for ram in tile1l tile1r tile2l tile2r rows1 rows2 ramobjl ramobjr pal; do
            grep -q -- "-$ram.bin.*(4096 bytes)" "$log" ||
                { echo "Missing preload for $ram in $log" >&2; exit 1; }
        done
        latest=$(find frames -maxdepth 1 -name "frame_*.png" | sort | tail -n 1)
        [[ -s $latest ]] || { echo "No FPGA frame for scene $scene. See $log." >&2; exit 1; }
        cp "$latest" "$BACKFI_REPLAY_ROOT/sim_results/$scene.png"
        echo "Replayed $scene"
    done
'
