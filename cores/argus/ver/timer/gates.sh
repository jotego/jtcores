#!/usr/bin/env bash
set -euo pipefail

main() {
    local test_dir root
    test_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    root=$(cd -- "$test_dir/../../../.." && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT

    cd "$root/cores/argus/sch/argus"
    kicad-cli sch export netlist --format kicadxml -o "$build/argus.xml" argus.kicad_sch
    cd "$build"
    python3 "$test_dir/raster_netlist.py" argus.xml > argus_reference_wiring.vh
    verilator --binary --timing -j 2 --top-module gate_test -Wno-TIMESCALEMOD \
        -DARGUS_GATE_TEST -I"$build" --Mdir "$build/obj" \
        "$test_dir/gate_test.sv" "$root/cores/argus/model/jtargus_timer.v" \
        "$root/modules/jtframe/hdl/jt74.v"
    "$build/obj/Vgate_test"
}

main "$@"
