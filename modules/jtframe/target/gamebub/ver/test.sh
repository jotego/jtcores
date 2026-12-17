#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${1:-$JTROOT/cores/gng/gamebub}/rtl"
sim=$(mktemp)
trap 'rm -f "$sim"' EXIT
if [[ -f jtframe_gamebub_lf.sv ]]; then
    if [[ -n "${XILINX_VIVADO:-}" ]]; then
        model="$XILINX_VIVADO/data/verilog/src"
        iverilog -g2012 -DSYNTHESIS -s glbl -s ram_tb -o "$sim" jtframe_dual_ram16.sv \
            "$here/ram_tb.sv" "$model/unisims/RAMB18E1.v" "$model/glbl.v"
        vvp "$sim"
    fi
    iverilog -g2012 -s lf_tb -o "$sim" jtframe_gamebub_lf.sv jtframe_lfbuf_line.sv \
        jtframe_blank_length.sv jtframe_dual_ram.sv "$here/lf_tb.sv"
    vvp "$sim"
    exit 0
fi
for ns in 3.5 8.0 5.4; do
    echo "Testing SDRAM access time $ns ns"
    iverilog -g2012 -s gng_tb -Pgng_tb.ACCESS_NS="$ns" -o "$sim" ./*.sv \
        "$JTFRAME/hdl/ver/mt48lc16m16a2.v" "$here/gng_tb.sv"
    mode=+quick
    if [[ "$ns" = 5.4 && "${FRAME:-0}" = 1 ]]; then mode=+frame; fi
    result=$(vvp "$sim" "$mode" 2>&1) || { echo "$result"; exit 1; }
    echo "$result"
    grep -q '^PASS Game Bub' <<< "$result"
done
