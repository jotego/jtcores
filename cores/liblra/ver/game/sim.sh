#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 15-12-2026

set -euo pipefail
root=$(cd "$(dirname "$0")/../../../.." && pwd)
cd "$root/cores/liblra/ver/liblrabl"
mkdir -p bin build reports
frames=${FRAMES:-920}
[[ $frames =~ ^[1-9][0-9]*$ ]] || exit 2
if [[ ! -s "$root/rom/liblrabl.rom" ]]; then
    echo "Generate rom/liblrabl.rom with jtframe mra liblra first" >&2
    exit 1
fi

docker run --rm --pull=never --entrypoint /bin/bash \
    -v "$root:$root" -w "$PWD" jotego/simulator:arm64 -ec '
    export JTROOT="$(realpath ../../../..)"
    export JTFRAME="$JTROOT/modules/jtframe" MODULES="$JTROOT/modules"
    export CORES="$JTROOT/cores" JTBIN="$JTROOT/release"
    export ROM="$JTROOT/rom" RLS="$JTROOT/release" MRA="$JTROOT/release/mra"
    export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
    if [[ ! -x bin/jtframe ]] || [[ -n $(find "$JTFRAME/src/jtframe" -name "*.go" -newer bin/jtframe -print -quit) ]]; then
        target="$PWD/bin/jtframe"
        (cd "$JTFRAME/src/jtframe" && go build -o "$target" .)
    fi
    exec jtsim -setname liblrabl -skipROM -mister -load -video "$@"
' sim "$frames" "$@" 2>&1 | tee "build/boot-$(date +%Y%m%d-%H%M%S).log"
