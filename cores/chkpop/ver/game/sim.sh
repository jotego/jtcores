#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 1-12-2026
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
set_dir="$root/cores/chkpop/ver/chaknpop"
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
mode=run
case "${1:-}" in
    --lint)
        mode=lint
        sim_args=(-lint);;
    --scene)
        mode=scene
        shift
        [[ $# -ge 1 ]] || { echo "Expected at least one scene frame number" >&2; exit 2; }
        for frame in "$@"; do
            [[ "$frame" =~ ^[0-9]+$ && -f "$set_dir/scenes/$frame/dump.bin" &&
                -f "$set_dir/scenes/$frame/mmr.bin" ]] || { echo "Missing scene $frame" >&2; exit 1; }
        done
        sim_args=("$@");;
    *)
        frames=${1:-360}
        [[ "$frames" =~ ^[1-9][0-9]*$ ]] || exit 2
        sim_args=(-load -video "$frames")
        if [[ $# -ge 2 ]]; then
            cab="$(cd "$(dirname "$2")" && pwd)/$(basename "$2")"
            sim_args+=("$cab")
        fi;;
esac

if [[ "$mode" != lint ]]; then
    if [[ -f "$rompath/chaknpop.zip" ]]; then
        export JTROOT="$root" JTFRAME="$root/modules/jtframe" CORES="$root/cores" JTBIN="$root/release"
        "$JTFRAME/bin/jtframemac" mra chkpop --nodbg --skipPocket --setname chaknpop --path "$rompath"
    fi
    [[ -s "$root/rom/chaknpop.rom" ]] || { echo "Missing chaknpop.rom. Set MAME_ROMPATH to the archive directory." >&2; exit 1; }
fi

mkdir -p "$set_dir/bin" "$set_dir/build"
docker run --rm --pull=never --entrypoint /bin/bash \
    -v "$root:$root" -w "$set_dir" jotego/simulator:arm64 -lc '
set -euo pipefail
export JTROOT="$(realpath "$PWD/../../../..")"
export JTFRAME="$JTROOT/modules/jtframe"
export MODULES="$JTROOT/modules"
export CORES="$JTROOT/cores"
export JTBIN="$JTROOT/release"
export ROM="$JTROOT/rom"
export RLS="$JTROOT/release"
export MRA="$JTROOT/release/mra"
export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
(cd "$JTFRAME/src/jtframe" && go build -o "$OLDPWD/bin/jtframe" .)
mode=$1
shift
if [[ "$mode" != scene ]]; then
    "$JTFRAME/bin/jtsim" -mister -setname chaknpop -skipROM "$@"
    exit
fi
mkdir -p sim_results
saved=$(mktemp -d build/scene-frames.XXXXXX)
if [[ -d frames ]]; then mv frames "$saved/"; fi
cleanup() {
    rm -rf frames
    if [[ -d "$saved/frames" ]]; then mv "$saved/frames" frames; fi
    rmdir "$saved"
    env -u CHKPOP_SCENE_DIR ../game/rest2bin.sh --delete
}
trap cleanup EXIT
first=1
for frame in "$@"; do
    export CHKPOP_SCENE_DIR="scenes/$frame"
    ../game/rest2bin.sh
    mkdir -p frames
    if [[ "$first" == 1 ]]; then
        "$JTFRAME/bin/jtsim" -mister -setname chaknpop -skipROM -d NOMAIN -d NOSOUND -load -video 5 \
            > "sim_results/$frame.log" 2>&1
        first=0
    else
        obj_dir/sim --video-limit -time 2000 > "sim_results/$frame.log" 2>&1
    fi
    image=$(find frames -maxdepth 1 -name "frame_*.png" | sort | tail -1)
    [[ -s "$image" ]] || { echo "No scene image for $frame" >&2; exit 1; }
    cp "$image" "sim_results/$frame.png"
    rm -f frames/frame_*.png frames/frames.crc
    echo "Rendered scene $frame"
done
' _ "$mode" "${sim_args[@]}"
