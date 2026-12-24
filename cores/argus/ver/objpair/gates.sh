#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$src/../../sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/cpu.xml" cpu.kicad_sch
    cd "$src"
    python3 pair_netlist.py "$build/cpu.xml" > "$build/pair.vh"
    verilator --quiet --binary --timing -j 3 --top-module test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST -I"$build" --Mdir "$build/obj" test.sv ../../model/jtargus_objpair.v
    "$build/obj/Vtest"
}

main "$@"
