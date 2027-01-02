#!/usr/bin/env bash
set -euo pipefail

main() {
    cd "$(dirname "$0")"
    obj=$(mktemp -d)
    trap 'rm -rf -- "$obj"' EXIT
    run_test rotation arcade_video.v
    run_test burst f2sdram_safe_terminator.sv -Wno-PROCASSWIRE
    run_test burst f2sdram_safe_terminator.sv -Wno-PROCASSWIRE -GDW=128
}

run_test() {
    local name=$1 source=$2
    shift 2
    verilator --quiet --binary --timing --top-module "$name" --Mdir "$obj/$name" \
        -Wno-WIDTH -Wno-IMPLICITSTATIC -Wno-PINMISSING "$@" \
        "../../hdl/sys/$source" "$name.sv"
    "$obj/$name/V$name"
}

main "$@"
