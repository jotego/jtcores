#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 30-11-2026

set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
setname=${1:-tumblep}
frames=${2:-180}
target=${3:-mister}
cab=${4:-}
image=${TMBLPP_SIM_IMAGE:-jotego/simulator:arm64}
roms=${ROMS_HOST:-"$HOME/.mame/roms-local"}

case "$setname" in
    tumblep|tumblepj|supbtime|supbtimea|supbtimej|chinatwn) ;;
    *) printf 'Unknown tmblpp set: %s\n' "$setname" >&2; exit 1 ;;
esac
case "$target" in
    mist|mister) ;;
    *) printf 'Unknown tmblpp simulator target: %s\n' "$target" >&2; exit 1 ;;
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
"$JTFRAME/bin/jtframemac" mra tmblpp --setname "$setname" --path "$roms" --skipPocket --nodbg

run="$CORES/tmblpp/ver/$setname"
mkdir -p "$run"
docker run --rm --pull=never \
    -v "$repo:/jtcores" \
    -e TMBLPP_SET="$setname" -e TMBLPP_FRAMES="$frames" -e TMBLPP_TARGET="$target" -e TMBLPP_CAB="$cab" \
    -w "/jtcores/cores/tmblpp/ver/$setname" "$image" -c '
        unset VERILATOR_ROOT
        export JTROOT=/jtcores JTFRAME=/jtcores/modules/jtframe MODULES=/jtcores/modules
        export CORES=/jtcores/cores JTBIN=/jtcores/release RLS=/jtcores/release
        export ROM=/jtcores/rom MRA=/jtcores/release/mra
        export PATH="$JTFRAME/bin:$PATH:."
        args=()
        if [[ "$TMBLPP_TARGET" == mister ]]; then args+=(-u JTFRAME_180SHIFT); fi
        if [[ -n "$TMBLPP_CAB" ]]; then args+=("$TMBLPP_CAB"); fi
        jtsim -setname "$TMBLPP_SET" -skipROM "-$TMBLPP_TARGET" -load -video "$TMBLPP_FRAMES" "${args[@]}"
    ' > "$run/sim.log" 2>&1
tail -12 "$run/sim.log"
