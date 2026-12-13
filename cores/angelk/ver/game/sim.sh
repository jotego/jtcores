#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 12-12-2026
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd)
set_dir="$root/cores/angelk/ver/angelkds"
mode=boot
if [[ "${1:-}" == --scene ]]; then
    mode=scene
    shift
    if (($# == 0)); then
        while IFS= read -r frame; do set -- "$@" "$frame"; done < <(
            for dir in "$set_dir"/scenes/[1-9]*; do
                frame=${dir##*/}
                if [[ -d "$dir" && "$frame" =~ ^[1-9][0-9]*$ ]]; then echo "$frame"; fi
            done | sort -n
        )
    fi
    [[ $# -gt 0 ]] || { echo 'No Angel Kids scenes to replay.' >&2; exit 2; }
    for frame in "$@"; do
        [[ "$frame" =~ ^[1-9][0-9]*$ && -s "$set_dir/scenes/$frame/dump.bin" &&
            -s "$set_dir/scenes/$frame/mmr.bin" ]] || { echo "Missing Angel Kids scene: $frame" >&2; exit 2; }
    done
else
    frames=${1:-180}
    [[ "$frames" =~ ^[1-9][0-9]*$ ]] || exit 2
    if (($#)); then shift; fi
    set -- "$frames" "$@"
fi

export JTROOT="$root" JTFRAME="$root/modules/jtframe" MODULES="$root/modules"
export CORES="$root/cores" JTBIN="$root/release" RLS="$root/release"
export ROM="$root/rom" MRA="$root/release/mra"
if [[ ! -s "$ROM/angelkds.rom" || -n ${MAME_ROMPATH+x} ]]; then
    rompath=${MAME_ROMPATH:-"$HOME/.mame/roms"}
    if [[ -z ${MAME_ROMPATH+x} && ! -r "$rompath/angelkds.zip" ]]; then
        rompath='/Volumes/home/roms/MAME 0.270 ROMs (split)'
    fi
    "$JTFRAME/bin/jtframemac" mra angelk --skipPocket --setname angelkds --path "$rompath"
fi
[[ -s "$ROM/angelkds.rom" ]] || { printf '%s\n' 'Angel Kids ROM missing. Set MAME_ROMPATH to the archive directory.' >&2; exit 1; }

mkdir -p "$set_dir/bin" "$set_dir/build"
run_log="$set_dir/build/boot.log"
if [[ "$mode" == scene ]]; then run_log="$set_dir/build/replay.log"; fi
docker run --rm --pull=never --entrypoint /bin/bash \
    -v "$root:$root" -w "$set_dir" jotego/simulator:arm64 -lc '
set -euo pipefail
export JTROOT="$(realpath "$PWD/../../../..")" JTFRAME="$(realpath "$PWD/../../../../modules/jtframe")"
export MODULES="$JTROOT/modules" CORES="$JTROOT/cores" JTBIN="$JTROOT/release"
export ROM="$JTROOT/rom" RLS="$JTBIN" MRA="$JTBIN/mra"
export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
exec 9>build/sim.lock
flock -n 9 || { echo "An Angel Kids simulation is already running." >&2; exit 1; }
(cd "$JTFRAME/src/jtframe" && go build -o "$OLDPWD/bin/jtframe" .)
mode=$1
shift
if [[ "$mode" == boot ]]; then
    unset ANGELK_SCENE
    ../game/rest2bin.sh --delete
    frames=$1
    shift
    exec jtsim -verilator -mister -setname angelkds -skipROM -load -video "$frames" "$@"
fi

(cd "$JTFRAME/src/jtutil" && go build -o "$OLDPWD/bin/jtutil" .)
jtutil sdram angelkds
mkdir -p sim_results
saved=$(mktemp -d build/replay-state.XXXXXX)
[[ ! -d frames ]] || mv frames "$saved/"
[[ ! -f test.wav ]] || mv test.wav "$saved/"
cleanup() {
    unset ANGELK_SCENE
    ../game/rest2bin.sh --delete
    rm -rf frames
    rm -f test.wav
    [[ ! -d "$saved/frames" ]] || mv "$saved/frames" .
    [[ ! -f "$saved/test.wav" ]] || mv "$saved/test.wav" .
    rmdir "$saved"
}
trap cleanup EXIT
trap "exit 130" INT
trap "exit 143" TERM

first=1
for frame in "$@"; do
    export ANGELK_SCENE="$PWD/scenes/$frame"
    log="$saved/scene.log"
    mkdir -p frames
    if [[ "$first" == 1 ]]; then
        command=(jtsim -verilator -mister -setname angelkds -skipROM -d NOMAIN -d NOSOUND -video 5)
        first=0
    else
        command=(obj_dir/sim --video-limit -time 2000)
    fi
    if ! { ../game/rest2bin.sh "$ANGELK_SCENE/dump.bin" && "${command[@]}"; } > "$log" 2>&1; then
        failed="build/replay-$frame-failed.log"
        mv "$log" "$failed"
        echo "Scene $frame failed. See $PWD/$failed" >&2
        exit 1
    fi
    image=$(find frames -maxdepth 1 -name "frame_*.png" -print | sort | tail -1)
    if [[ ! -s "$image" ]]; then
        failed="build/replay-$frame-failed.log"
        mv "$log" "$failed"
        echo "Scene $frame produced no frame. See $PWD/$failed" >&2
        exit 1
    fi
    mv "$image" "sim_results/$frame.png"
    mv "$log" "sim_results/$frame.log"
    rm -rf frames
    echo "Replayed angelkds scene $frame"
done
' _ "$mode" "$@" 2>&1 | tee "$run_log"
