#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$src/../../sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/video.xml" video.kicad_sch
    cd "$src"
    python3 colmix_netlist.py "$build/video.xml" > "$build/colmix.vh"
    verilator --quiet --binary --timing -j 3 --top-module test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST -I"$build" --Mdir "$build/obj" test.sv ../../hdl/jtargus_adder.v
    "$build/obj/Vtest"
}

main "$@"
