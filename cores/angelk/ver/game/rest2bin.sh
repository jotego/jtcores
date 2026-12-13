#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 13-12-2026

set -euo pipefail
setname=${ANGELK_SET:-angelkds}
case "$setname" in
    angelkds|spcpostn) ;;
    *) echo "Unsupported Angel Kids core set: $setname" >&2; exit 2 ;;
esac
set_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../$setname" && pwd)
files=(vram.bin sprram.bin palram.bin palext.bin mmr.bin)

if [[ "${1:-}" == --delete && -z "${ANGELK_SCENE:-}" ]]; then
    for file in "${files[@]}"; do
        rm -f -- "$set_dir/$file"
    done
    exit 0
fi
dump=${1:-}
if [[ "$dump" == --delete ]]; then dump="$ANGELK_SCENE/dump.bin"; fi
[[ -f "$dump" ]] || { echo 'Expected an Angel Kids dump.bin' >&2; exit 1; }
mmr="$(dirname -- "$dump")/mmr.bin"
[[ -f "$mmr" && $(wc -c < "$dump") -eq 4096 && $(wc -c < "$mmr") -eq 8 ]] || {
    echo "Unexpected Angel Kids scene layout: $dump" >&2
    exit 1
}

mkdir -p "$set_dir/build"
stage=$(mktemp -d "$set_dir/build/restore.XXXXXX")
cleanup() {
    for file in "${files[@]}"; do rm -f -- "$stage/$file"; done
    rmdir -- "$stage"
}
trap cleanup EXIT
cp "$dump" "$stage/vram.bin"
dd if="$dump" of="$stage/sprram.bin" bs=256 skip=12 count=1 2>/dev/null
dd if="$dump" of="$stage/palram.bin" bs=256 skip=13 count=1 2>/dev/null
dd if="$dump" of="$stage/palext.bin" bs=256 skip=14 count=1 2>/dev/null
cp "$mmr" "$stage/mmr.bin"
for file in "${files[@]}"; do
    mv -f -- "$stage/$file" "$set_dir/$file"
done
