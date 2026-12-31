#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    local -a options=()
    if (( $# > 1 )) || [[ $# == 1 && $1 != --rom ]]; then
        echo "Usage: $0 [--rom]" >&2
        exit 1
    fi
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$src/../../sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/argus.xml" argus.kicad_sch
    cd "$src"
    if (( $# )); then
        python3 ../video_gates.py "${ARGUS_ZIP:-${MAME_ROMS:?Set MAME_ROMS or ARGUS_ZIP}/argus.zip}" ag_10.bin 16384 2de696c4 > "$build/rom"
        options+=("+rom=$build/rom")
    fi
    python3 text_netlist.py "$build/argus.xml" > "$build/text.vh"
    verilator --quiet --binary --timing -j 3 --top-module test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST -I"$build" --Mdir "$build/obj" test.sv ../../model/jtargus_{text,txram}.v ../../hdl/jtargus_priority.v "$JTFRAME/hdl/jt74.v"
    "$build/obj/Vtest" "${options[@]}"
}

main "$@"
