#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 29-12-2026

set -euo pipefail

if [[ ${1:-} == --delete && -z ${WIZDFI_SCENE:-} ]]; then
    rm -f wizdfi_scene.hex wizdfi_flash.hex
    exit
fi
scene=${WIZDFI_SCENE:?Select a Wizard Fire scene}
[[ $(wc -c < "$scene/dump.bin") -eq 32768 && $(wc -c < "$scene/mmr.bin") -eq 35 ]] ||
    { echo "Invalid scene size in $scene" >&2; exit 1; }

words() {
    od -An -v -tx1 -j "$2" -N "$3" "$scene/$1" |
        awk -v addr="$(( $4 ))" -v swap="$5" '{
            for(i=1;i<=NF;i+=2) {
                printf "%06x%s%s\n",addr,$(i+swap),$(i+1-swap)
                addr+=2
            }
        }'
}

{
    words dump.bin     0 8192 0x380000 0
    words dump.bin  8192 4096 0x200000 0
    words dump.bin 12288 4096 0x202000 0
    words dump.bin 16384 4096 0x208000 0
    words dump.bin 20480 4096 0x20a000 0
    words dump.bin 24576 2048 0x20c000 0
    words dump.bin 26624 2048 0x20e000 0
    words dump.bin 28672 2048 0x340000 0
    words dump.bin 30720 2048 0x360000 0
    words mmr.bin      0   16 0x300000 1
    words mmr.bin     16   16 0x310000 1
    words mmr.bin     32    2 0x320000 1
    printf '%s\n' 3500000000 3700000000 3900080000
} > wizdfi_scene.hex
od -An -v -tx1 -j34 "$scene/mmr.bin" > wizdfi_flash.hex
