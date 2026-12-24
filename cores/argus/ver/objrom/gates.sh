#!/usr/bin/env bash
set -euo pipefail

main() {
    local src
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    cd "$src/../../sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/cpu.xml" cpu.kicad_sch
    cd "$build"
    python3 "$src/rom_netlist.py" cpu.xml
    verilator --quiet --binary --timing -j 3 --top-module test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST "$src/test.sv" "$src/../../model/jtargus_objrom.v"
    obj_dir/Vtest
}

main "$@"
