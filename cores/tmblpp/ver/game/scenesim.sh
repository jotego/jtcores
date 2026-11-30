#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 30-11-2026

set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
core=$(cd -- "$here/../.." && pwd -P)
repo=$(cd -- "$core/../.." && pwd -P)
setname=${1:?Usage: scenesim.sh SET [SCENE ...]}
shift
case "$setname" in
    tumblep|supbtime) target=mister ;;
    chinatwn) target=mist ;;
    *) echo "Unknown scene set: $setname" >&2; exit 2 ;;
esac
run="$core/ver/$setname"

if (( $# )); then
    scenes=("$@")
else
    scenes=()
    while IFS= read -r frame; do scenes+=("$frame"); done < <(
        for path in "$run"/scenes/*/; do
            frame=${path%/}
            frame=${frame##*/}
            if [[ "$frame" =~ ^[0-9]+$ ]]; then printf '%s\n' "$frame"; fi
        done | sort -n
    )
fi
(( ${#scenes[@]} > 0 )) || { echo "No captured scenes in $run/scenes" >&2; exit 1; }
for frame in "${scenes[@]}"; do
    [[ "$frame" =~ ^[0-9]+$ && -f "$run/scenes/$frame/dump.bin" &&
       -f "$run/scenes/$frame/mmr.bin" && -s "$run/scenes/$frame/screen.png" ]] || {
        echo "Incomplete scene: $run/scenes/$frame" >&2
        exit 1
    }
done

export JTROOT="$repo" JTFRAME="$repo/modules/jtframe" CORES="$repo/cores"
export MODULES="$repo/modules" JTBIN="$repo/release" ROM="$repo/rom"
export RLS="$JTBIN" MRA="$JTBIN/mra"
if [[ ${TMBLPP_SCENE_CONTAINER:-} != 1 ]]; then
    image=${TMBLPP_SIM_IMAGE:-jotego/simulator:arm64}
    roms=${ROMS_HOST:-${MAME_ROMPATH:-$HOME/.mame/roms-local}}
    docker image inspect "$image" >/dev/null
    "$JTFRAME/bin/jtframemac" mra tmblpp --setname "$setname" --path "$roms" --skipPocket --nodbg
    exec docker run --rm --pull=never --entrypoint /bin/bash -v "$repo:/jtcores" \
        -w "/jtcores/cores/tmblpp/ver/$setname" -e TMBLPP_SCENE_CONTAINER=1 "$image" \
        /jtcores/cores/tmblpp/ver/game/scenesim.sh "$setname" "${scenes[@]}"
fi

unset VERILATOR_ROOT
export PATH="$JTFRAME/bin:$PATH"
cd "$run"
mkdir -p sim_results build
hold=$(mktemp -d "$PWD/build/scene-original.XXXXXX")
cleanup() {
    unset TMBLPP_SCENE_DUMP
    "$here/rest2bin.sh" --delete
    rm -rf -- frames
    for name in frames test.wav framerate; do
        if [[ -e "$hold/$name" ]]; then mv -- "$hold/$name" "$name"; fi
    done
    rmdir "$hold"
}
for name in frames test.wav framerate; do
    if [[ -e "$name" ]]; then mv -- "$name" "$hold/$name"; fi
done
trap cleanup EXIT

jtframe mem tmblpp --target "$target" --local >build/scene-mem.log 2>&1
args=(-setname "$setname" -skipROM "-$target" -batch -d NOMAIN -d NOSOUND -d SIMSCENE -video 3)
if [[ "$target" == mister ]]; then args+=(-u JTFRAME_180SHIFT); fi
export TMBLPP_SCENE_DUMP="$PWD/scenes/${scenes[0]}/dump.bin"
if ! jtsim "${args[@]}" -load >build/scene-download.log 2>&1; then
    echo "ROM download failed. See $run/build/scene-download.log" >&2
    exit 1
fi
for bank in sdram_bank{0,1,2,3}.bin; do
    [[ -s "$bank" ]] || { echo "Missing downloaded SDRAM bank: $bank" >&2; exit 1; }
done

ln -sfn "$ROM/$setname.rom" rom.bin
if ! jtsim "${args[@]}" >build/scene-build.log 2>&1; then
    echo "Scene build failed. See $run/build/scene-build.log" >&2
    exit 1
fi

publish() {
    local frame=$1
    local images=('frames'/frame_*.png)
    local image=${images[${#images[@]}-1]}
    [[ -s "$image" ]] || { echo "No simulated frame for $frame" >&2; exit 1; }
    cp -- "$image" "sim_results/$frame.png"
    printf 'Replayed %s %s\n' "$setname" "$frame"
}

awk '/^make: Leaving directory / {runtime=1; next} runtime' build/scene-build.log >"sim_results/${scenes[0]}.log"
publish "${scenes[0]}"
for frame in "${scenes[@]:1}"; do
    log="sim_results/$frame.log"
    "$here/rest2bin.sh" "scenes/$frame/dump.bin" >"$log" 2>&1
    rm -rf -- frames
    mkdir frames
    if ! obj_dir/sim --video-limit >>"$log" 2>&1; then
        echo "Replay failed. See $run/$log" >&2
        exit 1
    fi
    publish "$frame"
done
printf 'Replayed %d scenes in %s\n' "${#scenes[@]}" "$run/sim_results"
