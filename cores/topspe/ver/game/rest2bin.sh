#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 12-12-2026

set -euo pipefail

if [[ ${1:-} == --delete ]]; then
    rm -f -- mmr.bin
    if [[ -z ${TOPSPE_SCENE:-} ]]; then exit 0; fi
    scene=${TOPSPE_SCENE%/dump.bin}
    if [[ ! -f "$scene/dump.bin" || $(wc -c < "$scene/dump.bin") -ne 282656 ]]; then
        printf 'Invalid Top Speed scene dump in %s\n' "$scene" >&2
        exit 1
    fi
    script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
    exec "$script_dir/dump2bin.sh" "$scene/dump.bin"
fi

if [[ ! -f rest.bin || $(wc -c < rest.bin) -ne 32 ]]; then
    printf 'Missing 32-byte Top Speed MMR block in rest.bin\n' >&2
    exit 1
fi
cp -- rest.bin mmr.bin
