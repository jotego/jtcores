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
    kicad-cli sch export netlist --format kicadxml -o "$build/argus.xml" "$src/../../sch/argus/argus.kicad_sch"
    cd "$src"
    if (( $# )); then
        python3 ../video_gates.py "${ARGUS_ZIP:-${MAME_ROMS:?Set MAME_ROMS or ARGUS_ZIP}/argus.zip}" \
            ag_17.bin 32768 0f12d09b > "$build/rom"
        options+=("+rom=$build/rom")
    fi
    python3 -B bg1_netlist.py "$build/argus.xml" > "$build/bg1.vh"
    iverilog -g2012 -DARGUS_GATE_TEST -s test -I"$build" -o "$build/test" \
        test.sv ../../model/jtargus_bg1.v "$JTFRAME/hdl/jt74.v"
    vvp "$build/test" "${options[@]}"
}

main "$@"
