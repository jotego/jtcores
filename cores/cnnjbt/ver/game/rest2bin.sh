#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 10-12-2026

set -euo pipefail

if [[ ${1:-} == --delete && -z ${CNNJBT_SCENE:-} ]]; then
    for image in pal.bin t0p1.bin t0p2.bin t1p1.bin t1p2.bin rs0.bin rs1.bin oram.bin; do
        [[ -L "$image" ]] || rm -f -- "$image"
    done
    exit 0
fi

scene=${CNNJBT_SCENE:?Select a cninjabl scene using CNNJBT_SCENE}
[[ $(wc -c < "$scene/dump.bin") -eq 34816 && $(wc -c < "$scene/mmr.bin") -eq 33 ]] || {
    echo "Unexpected scene size in $scene" >&2
    exit 1
}
cp "$scene/mmr.bin" rest.bin

slice() {
    dd if="$scene/dump.bin" of="$1" bs=2048 skip="$2" count="$3" status=none
}

slice pal.bin  0 4
slice t0p1.bin 4 2
slice t0p2.bin 6 2
slice t1p1.bin 8 2
slice t1p2.bin 10 2
slice rs0.bin 12 2
slice rs1.bin 14 2
slice oram.bin 16 1
