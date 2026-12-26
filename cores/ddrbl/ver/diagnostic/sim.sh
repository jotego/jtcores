#!/bin/bash
set -euo pipefail

main() {
    cd "$(dirname "$0")"
    ./build.sh
    cd build
    unzip -p "${DDRIBBLE_ZIP:-$MAME_ROMS/ddribble.zip}" '*690a04.bin' > e7.bin
    echo "f3e9acb2a7a9b4c8dee6838c1344a7a65c27ff77  e7.bin" | sha1sum -c
    jtframe mem ddrbl -l -t mister
    jtframe files sim ddrbl --local -t mister -m VERILATOR
    grep -E '/(jtddrbl_sound|jtframe_edge(_pulse)?|jtframe_sys6809|jtframe_hd6309_arith|mc6809i|jtframe_z80wait|jtframe_ram|jtframe_dual_ram|vlm5030)\.v$|/modules/jt12/' game.f > sound.f
    verilator --quiet --cc --build -j 4 -O3 -Wno-UNOPTFLAT --top-module jtddrbl_sound -f sound.f --exe "$PWD/../test.cpp"
    if [[ ${1:-} == all ]]; then
        printf '%s\n' -1 {0..9} ym | xargs -P "${JOBS:-4}" -n1 ./obj_dir/Vjtddrbl_sound
    else
        ./obj_dir/Vjtddrbl_sound "$@"
    fi
}

main "$@"
