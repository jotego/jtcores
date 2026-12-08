#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026

set -euo pipefail

names=(pf1 pf2 rs objram palhi pallo)
sizes=(4 4 2 1 1 1)

if [[ ${1:-} == --delete && -z ${DIETGO_SCENE_DUMP:-} ]]; then
    for name in "${names[@]}" mmr; do
        [[ -L "$name.bin" ]] || rm -f -- "$name.bin"
    done
    exit 0
fi

if [[ ${1:-} == --delete ]]; then
    dump=$DIETGO_SCENE_DUMP
else
    dump=${1:?Missing scene dump path}
fi
registers=$(dirname -- "$dump")/mmr.bin
[[ $(wc -c < "$dump") -eq 26624 && $(wc -c < "$registers") -eq 20 ]] || {
    echo "Expected 26624 bytes in dump.bin and 20 bytes in mmr.bin" >&2
    exit 1
}

offset=0
for index in "${!names[@]}"; do
    size=${sizes[$index]}
    dd if="$dump" of="${names[$index]}.bin" bs=2048 skip="$offset" count="$size" 2>/dev/null
    offset=$((offset+size))
done
cp -- "$registers" mmr.bin
