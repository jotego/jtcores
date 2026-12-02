#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 2-12-2026

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
setname=${1:-ninjemak}
frames=${2:-360}
case "$setname" in
    ninjemak|youma|youma2|galivan|galivan2|galivan3|dangar|dangara) ;;
    *) echo "Unsupported Ninja Emaki core set: $setname" >&2; exit 2 ;;
esac
set_dir="$root/cores/nnjema/ver/$setname"
rompath=${MAME_ROMPATH:-"/Volumes/home/roms/MAME 0.270 ROMs (split)"}
if [[ "$frames" == --lint ]]; then
    sim_args=(-lint)
else
    [[ "$frames" =~ ^[1-9][0-9]*$ ]] || exit 2
    export JTROOT="$root" JTFRAME="$root/modules/jtframe" CORES="$root/cores" JTBIN="$root/release"
    "$JTFRAME/bin/jtframemac" mra nnjema --nodbg --skipPocket --setname "$setname" --path "$rompath"
    [[ -s "$root/rom/$setname.rom" ]] || { echo "Missing ROM stream for $setname" >&2; exit 1; }
    sim_args=(-load -video "$frames")
    if [[ $# -ge 3 ]]; then
        cab="$(cd "$(dirname "$3")" && pwd)/$(basename "$3")"
        sim_args+=("$cab")
    fi
fi
mkdir -p "$set_dir/bin" "$set_dir/build"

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
"$JTFRAME/bin/jtsim" -mister -setname "$setname" -skipROM "$@"
' _ "$setname" "${sim_args[@]}"
