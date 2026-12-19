#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${1:-$JTROOT/cores/gng/gamebub}/rtl"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sim="$work/sim"
if [[ -f jtframe_gamebub_fb.sv ]]; then
    iverilog -g2012 -grelative-include -s fb_tb -o "$sim" jtframe_gamebub_fb.sv "$here/fb_tb.sv"
    vvp "$sim"
fi
if [[ -f jtframe_gamebub_lf.sv ]]; then
    iverilog -g2012 -grelative-include -s lf_tb -o "$sim" jtframe_gamebub_lf.sv jtframe_lfbuf_line.sv \
        jtframe_blank_length.sv jtframe_dual_ram.sv "$here/lf_tb.sv"
    vvp "$sim"
    exit 0
fi
sources=(./*.sv)
run_dir=$PWD
if [[ -f jtcps2_game_sdram.sv ]]; then
    # Icarus cannot parse the unpacked structures in fx68k. Keep the
    # simulation-only J68 memory files outside the synthesis directory.
    sources=(-DJTFRAME_J68)
    for file in ./*.sv; do
        [[ $file == ./fx68k*.sv ]] || sources+=("$file")
    done
    ln -s "$JTFRAME"/hdl/cpu/j68/*.mem "$PWD"/*.hex "$work/"
    run_dir=$work
fi
for ns in 3.5 8.0 5.4; do
    echo "Testing SDRAM access time $ns ns"
    iverilog -g2012 -grelative-include -s host_tb -Phost_tb.ACCESS_NS="$ns" -o "$sim" "${sources[@]}" \
        "$JTFRAME/hdl/ver/mt48lc16m16a2.v" "$here/host_tb.sv"
    mode=+quick
    if [[ "$ns" = 5.4 && "${FRAME:-0}" = 1 ]]; then mode=+frame; fi
    result=$(cd "$run_dir" && vvp "$sim" "$mode" 2>&1) || { echo "$result"; exit 1; }
    echo "$result"
    if grep -q '^ERROR:' <<< "$result"; then exit 1; fi
    grep -q '^PASS Game Bub' <<< "$result"
done
