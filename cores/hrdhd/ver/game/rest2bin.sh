#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026
set -euo pipefail

if [[ ${1:-} == --delete ]]; then
    if [[ -z ${HRDHD_SCENE:-} ]]; then
        rm -f spriteram.bin paletteram.bin mmr.bin
        exit 0
    fi
    set -- "$HRDHD_SCENE"
fi

scene=${1:-${HRDHD_SCENE:?Expected a Hard Head scene folder or HRDHD_SCENE}}
scene=${scene%/dump.bin}
if [[ ! -f "$scene/dump.bin" || ! -f "$scene/mmr.bin" ||
      $(wc -c < "$scene/dump.bin") -ne 8704 || $(wc -c < "$scene/mmr.bin") -ne 4 ]]; then
    echo "Expected 8704 bytes of video RAM and 4 bytes of MMR data in $scene" >&2
    exit 1
fi

dd if="$scene/dump.bin" of=spriteram.bin bs=512 count=16 2>/dev/null
dd if="$scene/dump.bin" of=paletteram.bin bs=512 skip=16 count=1 2>/dev/null
cp "$scene/mmr.bin" mmr.bin
