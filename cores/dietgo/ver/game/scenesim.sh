#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
core=$(cd -- "$here/../.." && pwd -P)
repo=$(cd -- "$core/../.." && pwd -P)
run="$core/ver/dietgo"
scenes=("$@")
if (( $# == 0 )); then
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
if [[ ${DIETGO_SCENE_CONTAINER:-} != 1 ]]; then
    image=${DIETGO_SIM_IMAGE:-jotego/simulator:arm64}
    roms=${ROMS_HOST:-${MAME_ROMPATH:-$HOME/.mame/roms-local}}
    docker image inspect "$image" >/dev/null
    "$JTFRAME/bin/jtframemac" mra dietgo --setname dietgo --path "$roms" --skipPocket --nodbg
    exec docker run --rm --pull=never --entrypoint /bin/bash -v "$repo:/jtcores" \
        -w /jtcores/cores/dietgo/ver/dietgo -e DIETGO_SCENE_CONTAINER=1 "$image" \
        /jtcores/cores/dietgo/ver/game/scenesim.sh "${scenes[@]}"
fi

cd "$run"
unset VERILATOR_ROOT
export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
mkdir -p sim_results build
hold=$(mktemp -d "$PWD/build/scene-original.XXXXXX")
protected=(frames test.wav framerate rom.bin rest.bin pf1.bin pf2.bin rs.bin objram.bin palhi.bin pallo.bin mmr.bin)
for name in "${protected[@]}"; do
    if [[ -e "$name" || -L "$name" ]]; then mv -- "$name" "$hold/$name"; fi
done
cleanup() {
    unset DIETGO_SCENE_DUMP
    "$here/rest2bin.sh" --delete
    rm -rf -- frames
    rm -f -- rom.bin rest.bin test.wav framerate
    for name in "${protected[@]}"; do
        if [[ -e "$hold/$name" || -L "$hold/$name" ]]; then mv -- "$hold/$name" "$name"; fi
    done
    rmdir "$hold"
}
trap cleanup EXIT

banks_match() {
    local chunks=(256 512 1024 288)
    local offset=0 bank count
    for bank in "${!chunks[@]}"; do
        count=${chunks[$bank]}
        [[ -s "sdram_bank$bank.bin" && ! "$core/cfg/mame2mra.toml" -nt "sdram_bank$bank.bin" ]] || return 1
        cmp -s <(dd if="$ROM/dietgo.rom" bs=2048 skip="$offset" count="$count" status=none) \
            <(dd if="sdram_bank$bank.bin" bs=2048 count="$count" conv=swab status=none) || return 1
        offset=$((offset+count))
    done
}

ln -sfn "$ROM/dietgo.rom" rom.bin
args=(-setname dietgo -skipROM -mister -batch -fast -d NOMAIN -d NOSOUND -d SIMSCENE -video 3 -u JTFRAME_180SHIFT)
export DIETGO_SCENE_DUMP="$PWD/scenes/${scenes[0]}/dump.bin"
if ! banks_match; then
    if ! jtsim "${args[@]}" -load >build/scene-download.log 2>&1 || ! banks_match; then
        echo "ROM download failed. See $run/build/scene-download.log" >&2
        exit 1
    fi
    ln -sfn "$ROM/dietgo.rom" rom.bin
fi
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
    printf 'Replayed dietgo %s\n' "$frame"
}

awk '/^Verilator sim starts/ {runtime=1} runtime' build/scene-build.log >"sim_results/${scenes[0]}.log"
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
