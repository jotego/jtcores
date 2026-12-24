#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    local -a options=()
    if (( $# > 1 )) || [[ $# == 1 && $1 != --rom && $1 != --full && $1 != --timing ]]; then
        echo "Usage: $0 [--rom | --full | --timing]" >&2
        exit 1
    fi
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$src/../../sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/argus.xml" argus.kicad_sch
    cd "$src"
    if (( $# )); then
        python3 rom_vectors.py "${ARGUS_ZIP:-${MAME_ROMS:?Set MAME_ROMS or ARGUS_ZIP}/argus.zip}" "$build/vectors"
    fi
    if [[ ${1:-} == --timing ]]; then
        python3 map_netlist.py "$build/argus.xml" --timing > "$build/map.vh"
        iverilog -g2012 -DARGUS_MAP_TIMING -s timing -I"$build" -o "$build/timing" timing.sv "$JTFRAME/hdl/jt74.v"
        vvp "$build/timing" "+vectors=$build/vectors"
        return
    fi
    python3 map_netlist.py "$build/argus.xml" > "$build/map.vh"
    verilator --quiet --binary --timing -j 3 --top-module test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST -I"$build" --Mdir "$build/obj" test.sv ../../model/jtargus_map.v "$JTFRAME/hdl/jt74.v"
    if [[ ${1:-} == --full ]]; then
        options+=(+full)
    fi
    if (( $# )); then
        "$build/obj/Vtest" "+vectors=$build/vectors" "${options[@]}"
    else
        "$build/obj/Vtest"
    fi
}

main "$@"
