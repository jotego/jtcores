#!/bin/bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 15-10-2026

set -euo pipefail
setname=$(basename "$PWD")
if [[ $setname == game ]]; then setname=sectrzont; fi
if [[ ${1:-} == --set ]]; then
    setname=${2:?Missing set name}
    shift 2
fi
case "$setname" in
    seicross|seicrossa|sectrzon|sectrzona|sectrzont) frames=360 ;;
    friskyt|friskyta|friskytb) frames=1150 ;;
    radrad|radradj) frames=560 ;;
    *) echo "Run from a Seicro set directory or pass --set <setname>" >&2; exit 1 ;;
esac
cd "$(dirname "$0")/../$setname"
if [[ $setname == friskyt* ]]; then
    export SEICRO_NVRAM_FILE="$ROM/$(tr "[:lower:]" "[:upper:]" <<< "$setname").RAM"
    if [[ -f boot.nvm ]]; then export SEICRO_NVRAM_FILE="$PWD/boot.nvm"; fi
fi
if (( $# == 0 )); then set -- -video "$frames" -time "$((frames * 17))" boot.cab; fi
exec jtsim -setname "$setname" -mister -load -batch -fast "$@"
