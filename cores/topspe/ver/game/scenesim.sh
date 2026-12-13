#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 12-12-2026

set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd -P)
run="$root/cores/topspe/ver/topspeed"
game="$run/../game"
rom="$root/rom/topspeed.rom"
image=${JTSIM_IMAGE:-jotego/simulator:arm64}
scenes=("$@")

if [[ $# -eq 0 ]]; then
    scenes=()
    while IFS= read -r frame; do scenes+=("$frame"); done < <(
        for path in "$run"/scenes/*/; do
            frame=${path%/}
            frame=${frame##*/}
            if [[ "$frame" =~ ^[0-9]+$ ]]; then printf '%s\n' "$frame"; fi
        done | sort -n
    )
fi
if [[ ${#scenes[@]} -eq 0 || ! -s "$rom" ]]; then
    printf 'Replay requires captured Top Speed scenes and %s\n' "$rom" >&2
    exit 1
fi
for frame in "${scenes[@]}"; do
    if [[ ! "$frame" =~ ^[0-9]+$ || ! -f "$run/scenes/$frame/dump.bin" ||
        $(wc -c < "$run/scenes/$frame/dump.bin") -ne 282656 ]]; then
        printf 'Invalid Top Speed scene %s\n' "$frame" >&2
        exit 1
    fi
done

if [[ ${TOPSPE_REPLAY_CONTAINER:-} != 1 ]]; then
    arch=$(docker image inspect --format '{{.Architecture}}' "$image")
    mkdir -p "$game/bin/$arch"
    for helper in jtframe jtutil; do
        source_dir="$root/modules/jtframe/src/$helper"
        binary="$game/bin/$arch/$helper"
        if [[ ! -x "$binary" || -n "$(find "$source_dir" \( -name '*.go' -o -name go.mod -o -name go.sum \) -newer "$binary" -print -quit)" ]]; then
            (cd -- "$source_dir" && GOOS=linux GOARCH="$arch" CGO_ENABLED=0 go build -o "$binary" .)
        fi
    done
    exec docker run --rm --pull=never --network none \
        --mount "type=bind,src=$root,dst=/jtcores" --workdir /jtcores \
        --env TOPSPE_REPLAY_CONTAINER=1 --env TOPSPE_REPLAY_ARCH="$arch" \
        --entrypoint /bin/bash "$image" /jtcores/cores/topspe/ver/game/scenesim.sh "${scenes[@]}"
fi

git config --global --add safe.directory "$root"
export PATH="$game/bin/${TOPSPE_REPLAY_ARCH:?}:$PATH"
set +u
source "$root/setprj.sh" ""
set -u
cd -- "$run"
mkdir -p build sim_results

hold=$(mktemp -d "$PWD/build/boot-output.XXXXXXXX")
boot_outputs=(frames framerate test.wav ch0.wav ch1.wav ch2.wav)
for name in "${boot_outputs[@]}"; do
    if [[ -e "$name" ]]; then mv -- "$name" "$hold/"; fi
done
restore_boot_output() {
    rm -rf -- "${boot_outputs[@]}"
    for name in "${boot_outputs[@]}"; do
        if [[ -e "$hold/$name" ]]; then mv -- "$hold/$name" "$name"; fi
    done
    rmdir "$hold"
}
trap restore_boot_output EXIT

jtframe mem topspe --target mister --local >build/scene-mem.log 2>&1
args=(-setname topspeed -skipROM -mister -batch -d NOMAIN -d NOSOUND -d SIMSCENE -video 3)
export TOPSPE_SCENE="$PWD/scenes/${scenes[0]}"
load=0
for bank in sdram_bank{0,1,2,3}.bin; do
    if [[ ! -s "$bank" || "$rom" -nt "$bank" ]]; then load=1; fi
done
if [[ "$load" == 1 ]]; then
    jtsim "${args[@]}" -load >build/scene-download.log 2>&1
    grep -aq 'ROM file transfered' build/scene-download.log
fi
if ! jtsim "${args[@]}" >build/scene-build.log 2>&1 ||
    ! grep -aq 'Frame rate:' build/scene-build.log; then
    printf 'Replay build failed. See %s/build/scene-build.log\n' "$run" >&2
    exit 1
fi

publish() {
    local frame=$1 image
    local images=(frames/frame_*.png)
    image=${images[${#images[@]}-1]}
    if [[ ! -s "$image" ]] || ! grep -aq 'Frame rate:' "sim_results/$frame.log"; then
        printf 'No complete replay for %s. See %s/sim_results/%s.log\n' "$frame" "$run" "$frame" >&2
        exit 1
    fi
    cp -- "$image" "sim_results/$frame.png"
    printf 'Replayed Top Speed scene %s\n' "$frame"
}

awk '/Verilator sim starts/ { simulation=1 } simulation' build/scene-build.log >"sim_results/${scenes[0]}.log"
publish "${scenes[0]}"

for frame in "${scenes[@]:1}"; do
    log="sim_results/$frame.log"
    "$game/dump2bin.sh" "scenes/$frame/dump.bin" >"$log" 2>&1
    rm -rf -- frames
    mkdir frames
    if ! obj_dir/sim --video-limit >>"$log" 2>&1; then
        printf 'Replay failed. See %s/%s\n' "$run" "$log" >&2
        exit 1
    fi
    publish "$frame"
done
printf 'Replayed %s Top Speed scenes in %s/sim_results\n' "${#scenes[@]}" "$run"
