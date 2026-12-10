#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 10-12-2026

set -euo pipefail

here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
run="$repo/cores/cnnjbt/ver/cninjabl"
image=${JTFRAME_SIM_IMAGE:-jotego/simulator:arm64}

[[ -s "$repo/rom/cninjabl.rom" ]] || { echo 'Generate cninjabl.rom with jtframe mra cnnjbt first.' >&2; exit 1; }
mkdir -p "$run/bin"

exec docker run --rm --pull=never --platform linux/arm64 \
    --mount "type=bind,source=$repo,target=/jtcores" \
    --workdir /jtcores/cores/cnnjbt/ver/cninjabl \
    --entrypoint bash "$image" -c '
        set -eo pipefail
        export JTROOT=/jtcores JTFRAME=/jtcores/modules/jtframe CORES=/jtcores/cores
        export MODULES=/jtcores/modules JTBIN=/jtcores/release ROM=/jtcores/rom
        export RLS=/jtcores/release MRA=/jtcores/release/mra
        export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
        unset VERILATOR_ROOT
        export GOCACHE="$PWD/bin/go-cache" GOMODCACHE="$PWD/bin/go-mod"
        if [[ ! -x bin/jtframe || -n $(find "$JTFRAME/src/jtframe" -type f \( -name "*.go" -o -name "go.mod" -o -name "go.sum" \) -newer bin/jtframe -print -quit) ]]; then
            go build -C "$JTFRAME/src/jtframe" -o "$PWD/bin/jtframe" .
        fi
        if [[ -e rom.bin && ! -L rom.bin ]]; then
            echo "Expected rom.bin to be a symlink." >&2
            exit 1
        fi
        ln -sfn "$ROM/cninjabl.rom" rom.bin
        trap "ln -sfn ../../../../rom/cninjabl.rom rom.bin" EXIT
        if [[ ${1:-} == --replay ]]; then
            shift
            ../game/replay.sh --container "$@"
            exit
        fi
        if [[ $# == 0 ]]; then set -- -load -video 180; fi
        jtsim -setname cninjabl -skipROM -mist -batch -fast "$@"
    ' cnnjbt-sim "$@"
