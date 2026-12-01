#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 1-12-2026
set -euo pipefail

if [[ "${1:-}" == --delete && -z "${CHKPOP_SCENE_DIR:-}" ]]; then
    rm -f txram.bin objram.bin bitmap.bin mmr.bin
    exit 0
fi
scene=${CHKPOP_SCENE_DIR:?Expected CHKPOP_SCENE_DIR}
[[ $(wc -c < "$scene/dump.bin") -eq 34048 && $(wc -c < "$scene/mmr.bin") -eq 4 ]] || {
    echo "Unexpected Chack'n Pop dump size in $scene" >&2
    exit 1
}
dd if="$scene/dump.bin" of=txram.bin bs=256 count=4 2>/dev/null
dd if="$scene/dump.bin" of=objram.bin bs=256 skip=4 count=1 2>/dev/null
dd if="$scene/dump.bin" of=bitmap.bin bs=256 skip=5 2>/dev/null
cp "$scene/mmr.bin" mmr.bin
