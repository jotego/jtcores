#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 08-12-2026
set -euo pipefail

frames=${1:-460}
rom_dir=${2:-${MAME_ROMPATH:-"$HOME/.mame/roms-local"}}
cabinet=${3:-}
setname=${4:-hardhead}
case "$setname" in
    hardhead|hardheadb|hardheadb3|pop_hh) ;;
    *) echo "Unsupported Hard Head set: $setname" >&2; exit 2;;
esac
[[ "$frames" =~ ^[1-9][0-9]*$ ]]
repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)
set_path="cores/hrdhd/ver/$setname"
set_dir="$repo_root/$set_path"
image=${JTCORE_SIM_IMAGE:-jotego/simulator:arm64}

mkdir -p "$set_dir/bin"
rom_dir=$(cd "$rom_dir" && pwd)
test -r "$rom_dir/hardhead.zip" || test -r "$rom_dir/$setname.zip"
docker image inspect "$image" >/dev/null

if [[ -n "$cabinet" ]]; then
    test -r "$set_dir/$cabinet"
fi

docker run --rm --pull=never --entrypoint /bin/bash \
    -v "$repo_root:/jtcores" -v "$rom_dir:/mame-roms:ro" -w "/jtcores/$set_path" \
    -e JTROOT=/jtcores -e JTFRAME=/jtcores/modules/jtframe \
    -e MODULES=/jtcores/modules -e CORES=/jtcores/cores \
    -e JTBIN=/jtcores/release -e ROM=/jtcores/rom \
    -e RLS=/jtcores/release -e MRA=/jtcores/release/mra \
    "$image" -ec '
        set_dir=$PWD
        (cd "$JTFRAME/src/jtframe" && go build -o "$set_dir/bin/jtframe" .)
        export PATH="$PWD/bin:$JTFRAME/bin:$PATH"
        jtframe mra hrdhd --setname "$3" --path /mame-roms --skipPocket
        test "$(wc -c < "$ROM/$3.rom")" -eq $((0xa0004))
        args=(-fast -mister -setname "$3" -skipROM -load -video "$1")
        if [[ -n "$2" ]]; then args+=("$2"); fi
        exec jtsim "${args[@]}"
    ' _ "$frames" "$cabinet" "$setname"
