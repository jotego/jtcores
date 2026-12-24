#!/usr/bin/env bash
set -euo pipefail

main() (
    local src build xml
    if (( $# > 1 )); then
        echo "Usage: $0 [unified-kicad.xml]" >&2
        exit 1
    fi
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    if (( $# )); then
        xml=$(realpath -- "$1")
    else
        xml="$build/argus.xml"
        cd "$src/../../sch/argus"
        kicad-cli sch export netlist --format kicadxml -o "$xml" argus.kicad_sch
    fi
    cd "$build"
    python3 -B "$src/addr_netlist.py" "$xml" > addr.vh
    verilator --quiet --binary --timing -j 3 --top-module test \
        -DARGUS_GATE_TEST -I. --Mdir obj "$src/test.sv" "$src/../../model/jtargus_objaddr.v"
    obj/Vtest
)

main "$@"
