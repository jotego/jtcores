#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$build"
    vlib work
    vlog -quiet -timescale 1ns/1ps -sv +define+ARGUS_TIMING "$JTFRAME/hdl/jt74.v" "$src/objdma/timing.sv"
    run_case 'min_setup=93 setup_errors=0 data_errors=0 address_errors=0 end_errors=0 release_errors=0' +period=333
    run_case 'min_setup=40 setup_errors=0 data_errors=0 address_errors=0 end_errors=0 release_errors=0' +period=280
    run_case 'min_setup=39 setup_errors=480' +period=279
    run_case 'min_setup=10 setup_errors=480' +period=250
    run_case 'data_errors=480' +period=167
    run_case '480 correct addresses without release' -gLOAD_MSB=0
    run_case 'simultaneous preset and clear' -gHOLD_CLEAR=1
    run_case 'release_errors=2' +guard=60
    run_case 'release_errors=2' +guard=0
    echo "PASS Argus delayed copy and controls"
    vcom -quiet -2008 "$JTFRAME"/hdl/cpu/t80/{T80_Reg,T80_MCode,T80_ALU,T80,T80s}.vhd
    vlog -quiet -timescale 1ns/1ps -sv "$JTFRAME"/hdl/{jtframe_edge.v,cpu/jtframe_z80.v,ram/jtframe_ram.v} \
        "$src"/../hdl/jtargus_{bus,irq,main}.v "$src/maincpu/test.sv"
    vsim -c test -do 'run -all;quit -f' > mixed.log 2>&1 || { cat mixed.log; return 1; }
    grep 'PASS Argus Z80' mixed.log || { cat mixed.log; return 1; }
}

run_case() {
    local expected=$1
    shift
    vsim -c argus_copy_timing "$@" -do 'run -all;quit -f' > result.log 2>&1 || { cat result.log; return 1; }
    grep -E 'RESULT |CONTROL ' result.log
    grep -Fq "$expected" result.log
}

main "$@"
