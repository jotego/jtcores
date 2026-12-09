#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail

if [[ ${1:-} == --delete ]]; then
    rm -f tile1l.bin tile1r.bin tile2l.bin tile2r.bin rows1.bin rows2.bin ramobjl.bin ramobjr.bin pal.bin
    if [[ -z "${BACKFI_SCENE:-}" ]]; then
        exit 0
    fi
    scene=$BACKFI_SCENE
else
    scene=${1:?Pass the scene directory}
fi

dump="$scene/dump.bin"
mmr="$scene/mmr.bin"
[[ -f "$dump" && $(wc -c <"$dump") -eq 36864 ]]
[[ -f "$mmr" && $(wc -c <"$mmr") -eq 44 ]]

dd if="$dump" of=tile1l.bin bs=4096 count=1 status=none
dd if="$dump" of=tile1r.bin bs=4096 skip=1 count=1 status=none
dd if="$dump" of=tile2l.bin bs=4096 skip=2 count=1 status=none
dd if="$dump" of=tile2r.bin bs=4096 skip=3 count=1 status=none
dd if="$dump" of=rows1.bin bs=4096 skip=4 count=1 status=none
dd if="$dump" of=rows2.bin bs=4096 skip=5 count=1 status=none
dd if="$dump" of=ramobjl.bin bs=4096 skip=6 count=1 status=none
dd if="$dump" of=ramobjr.bin bs=4096 skip=7 count=1 status=none
dd if="$dump" of=pal.bin bs=4096 skip=8 count=1 status=none
cp "$mmr" rest.bin
