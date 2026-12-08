#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
setname=${1:-dietgo}
frames=${2:-180}
cab=${3:-}
image=${DIETGO_SIM_IMAGE:-jotego/simulator:arm64}
roms=${ROMS_HOST:-${MAME_ROMPATH:-$HOME/.mame/roms-local}}

case "$setname" in
    dietgo|dietgoe|dietgoea|dietgoeb|dietgou|dietgoj) ;;
    *) printf 'Unknown Diet Go Go set: %s\n' "$setname" >&2; exit 1 ;;
esac
[[ "$frames" =~ ^[1-9][0-9]*$ ]] || { printf 'Invalid frame count: %s\n' "$frames" >&2; exit 1; }
if [[ -n "$cab" ]]; then
    [[ -f "$cab" && "$cab" == *.cab ]] || { printf 'Invalid cabinet inputs: %s\n' "$cab" >&2; exit 1; }
    cab=$(cd "$(dirname "$cab")" && pwd)/$(basename "$cab")
    [[ "$cab" == "$repo/"* ]] || { printf 'Cabinet input file must be inside the repository\n' >&2; exit 1; }
    cab=/jtcores/${cab#"$repo/"}
fi

export JTROOT="$repo" JTFRAME="$repo/modules/jtframe" CORES="$repo/cores"
export MODULES="$repo/modules" JTBIN="$repo/release"
docker image inspect "$image" >/dev/null
"$JTFRAME/bin/jtframemac" mra dietgo --setname "$setname" --path "$roms" --skipPocket --nodbg

run="$CORES/dietgo/ver/$setname"
mkdir -p "$run"
docker run --rm --pull=never \
    -v "$repo:/jtcores" \
    -e DIETGO_SET="$setname" -e DIETGO_FRAMES="$frames" -e DIETGO_CAB="$cab" \
    -w "/jtcores/cores/dietgo/ver/$setname" "$image" -c '
        set -e
        unset VERILATOR_ROOT
        export JTROOT=/jtcores JTFRAME=/jtcores/modules/jtframe MODULES=/jtcores/modules
        export CORES=/jtcores/cores JTBIN=/jtcores/release RLS=/jtcores/release
        export ROM=/jtcores/rom MRA=/jtcores/release/mra
        export PATH="$PWD/bin:$JTFRAME/bin:$PATH:."
        args=()
        if [[ -n "$DIETGO_CAB" ]]; then args+=("$DIETGO_CAB"); fi
        jtsim -setname "$DIETGO_SET" -skipROM -mister -load -video "$DIETGO_FRAMES" -u JTFRAME_180SHIFT "${args[@]}"
    ' > "$run/sim.log" 2>&1 || { tail -60 "$run/sim.log" >&2; exit 1; }
tail -12 "$run/sim.log"
