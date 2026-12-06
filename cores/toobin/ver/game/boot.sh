#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 02-12-2026
set -eo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
root=$(cd -- "$here/../../../.." && pwd)
setname=${1:-toobin}
frames=${2:-180}
case "$setname" in
    toobin|toobin1|toobin2|toobin2e|toobine|toobing) ;;
    *) printf 'Unknown Toobin set: %s\n' "$setname" >&2; exit 2 ;;
esac
shift "$(( $# < 2 ? $# : 2 ))"
sim_options=("$@")
set --

source "$root/setprj.sh"
dir="$here/../$setname"
mkdir -p "$dir/build"
cd "$dir"
nvram_default="$ROM/$(printf '%s' "$setname" | tr '[:lower:]' '[:upper:]').RAM"
if [[ ! -e nvram.bin && ! -L nvram.bin && -f "$nvram_default" ]]; then
    ln -sr -- "$nvram_default" nvram.bin
fi

synth_vhdl() {
    local entity=$1 output temporary
    shift
    output="build/$entity.v"
    temporary=$(mktemp "$output.XXXXXX")
    if ! "${GHDL:-ghdl}" --synth --std=93 -fsynopsys -fexplicit --out=verilog \
        "$@" -e "$entity" > "$temporary"; then
        rm -f -- "$temporary"
        return 1
    fi
    mv -- "$temporary" "$output"
}

hdl="$CORES/toobin/hdl"
synth_vhdl jttoobin_68010_kernel \
    "$hdl/tg68kc/TG68K_Pack.vhd" "$hdl/tg68kc/TG68K_ALU.vhd" "$hdl/tg68kc/TG68KdotC_Kernel.vhd" \
    "$hdl/tg68kc/jttoobin_68010_kernel.vhd"
synth_vhdl pokey "$hdl/pokey/pokey.vhd"
jtsim -verilator -mister -setname "$setname" -skipROM -load -video "$frames" "${sim_options[@]}"
