#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 2-12-2026
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
setname=${1:?Expected set name}
shift
case "$setname" in
    ninjemak|galivan|dangar) ;;
    *) echo "Unsupported scene set: $setname" >&2; exit 2 ;;
esac
set_dir="$root/cores/nnjema/ver/$setname"
[[ $# -ge 1 ]] || { echo "Expected at least one scene frame number" >&2; exit 2; }
for frame in "$@"; do
    [[ "$frame" =~ ^[0-9]+$ && -f "$set_dir/scenes/$frame/dump.bin" &&
        -f "$set_dir/scenes/$frame/mmr.bin" ]] || { echo "Missing scene $frame for $setname" >&2; exit 1; }
done
mkdir -p "$set_dir/bin" "$set_dir/build" "$set_dir/sim_results"
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
export JTROOT="$root" JTFRAME="$root/modules/jtframe" CORES="$root/cores" JTBIN="$root/release"
"$JTFRAME/bin/jtframemac" mra nnjema --nodbg --skipPocket --setname "$setname" --path "$rompath"
[[ -s "$root/rom/$setname.rom" ]] || { echo "Missing ROM stream for $setname" >&2; exit 1; }

docker run --rm --pull=never --entrypoint /bin/bash \
    -v "$root:$root" -w "$set_dir" jotego/simulator:arm64 -lc '
set -euo pipefail
export JTROOT="$(realpath "$PWD/../../../..")"
export JTFRAME="$JTROOT/modules/jtframe" MODULES="$JTROOT/modules" CORES="$JTROOT/cores"
export JTBIN="$JTROOT/release" ROM="$JTROOT/rom" RLS="$JTROOT/release" MRA="$JTROOT/release/mra"
export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
if [[ ! -x bin/jtframe ]]; then
    (cd "$JTFRAME/src/jtframe" && go build -o "$OLDPWD/bin/jtframe" .)
fi
setname=$1
shift
saved=$(mktemp -d build/scene-frames.XXXXXX)
if [[ -d frames ]]; then mv frames "$saved/"; fi
cleanup() {
    rm -rf frames
    if [[ -d "$saved/frames" ]]; then mv "$saved/frames" frames; fi
    rmdir "$saved"
    env -u NNJEMA_RESTORE_DIR ../game/rest2bin.sh --delete
}
trap cleanup EXIT
first=1
for frame in "$@"; do
    export NNJEMA_RESTORE_DIR="scenes/$frame"
    ../game/rest2bin.sh
    mkdir -p frames
    if [[ "$first" == 1 ]]; then
        "$JTFRAME/bin/jtsim" -mister -setname "$setname" -skipROM -d NOMAIN -d NOSOUND -load -video 4 \
            > "sim_results/$frame.log" 2>&1
        first=0
    else
        obj_dir/sim --video-limit -time 2000 > "sim_results/$frame.log" 2>&1
    fi
    image=$(find frames -maxdepth 1 -name "frame_*.png" | sort | tail -1)
    [[ -s "$image" ]] || { echo "No scene image for $frame" >&2; exit 1; }
    cp "$image" "sim_results/$frame.png"
    rm -f frames/frame_*.png frames/frames.crc
    echo "Rendered $setname scene $frame"
done
' _ "$setname" "$@"
