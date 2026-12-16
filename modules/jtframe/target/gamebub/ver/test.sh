#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "${1:-$JTROOT/cores/gng/gamebub}/rtl"
sim=$(mktemp)
trap 'rm -f "$sim"' EXIT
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
