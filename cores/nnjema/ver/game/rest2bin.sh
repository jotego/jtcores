#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 2-12-2026
set -euo pipefail

if [[ "${1:-}" == --delete && -z "${NNJEMA_RESTORE_DIR:-}" ]]; then
    rm -f vcode.bin vattr.bin oram.bin rest.bin
    exit 0
fi
scene=${NNJEMA_RESTORE_DIR:?Expected NNJEMA_RESTORE_DIR}
[[ $(wc -c < "$scene/dump.bin") -eq 2560 && $(wc -c < "$scene/mmr.bin") -eq 8 ]] || {
    echo "Unexpected NNJEMA scene size in $scene" >&2
    exit 1
}
dd if="$scene/dump.bin" of=vcode.bin bs=512 count=2 2>/dev/null
dd if="$scene/dump.bin" of=vattr.bin bs=512 skip=2 count=2 2>/dev/null
dd if="$scene/dump.bin" of=oram.bin bs=512 skip=4 count=1 2>/dev/null
cp "$scene/mmr.bin" rest.bin
