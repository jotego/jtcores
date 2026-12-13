#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 12-12-2026

set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../../.." && pwd -P)
frames=${1:-450}
image=${JTSIM_IMAGE:-jotego/simulator:arm64}

if [[ $# -gt 1 || ! "$frames" =~ ^[1-9][0-9]*$ ]]; then
    printf 'Usage: %s [frames]\n' "$0" >&2
    exit 2
fi

if [[ ! -s "$root/rom/topspeed.rom" ]]; then
    printf 'Missing verified World ROM image at %s/rom/topspeed.rom\n' "$root" >&2
    exit 1
fi

ver_dir="$root/cores/topspe/ver"
jtframe_src="$root/modules/jtframe/src/jtframe"
sim_arch=$(docker image inspect --format '{{.Architecture}}' "$image")
helper="$ver_dir/game/bin/$sim_arch/jtframe"
mkdir -p "$ver_dir/topspeed" "$(dirname -- "$helper")"

if [[ ! -x "$helper" || -n "$(find "$jtframe_src" \( -name '*.go' -o -name go.mod -o -name go.sum \) -newer "$helper" -print -quit)" ]]; then
    (cd -- "$jtframe_src" && GOOS=linux GOARCH="$sim_arch" CGO_ENABLED=0 go build -o "$helper" .)
fi

docker run --rm --pull=never --network none \
    --mount "type=bind,src=$root,dst=/jtcores" \
    --workdir /jtcores "$image" -lc '
        set -eo pipefail
        git config --global --add safe.directory /jtcores
        export PATH="/jtcores/cores/topspe/ver/game/bin/$2:$PATH"
        source setprj.sh ""
        cd cores/topspe/ver/topspeed
        jtsim -setname topspeed -skipROM -mister -load -video "$1" ../game/boot.cab |& tee boot.log
        test -s frames/frames.crc
        grep -aq "Frame rate:" boot.log
    ' topspe "$frames" "$sim_arch"
