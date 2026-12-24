#!/usr/bin/env bash
set -euo pipefail

main() {
    local src archive mode=
    local -a board=() map=() sound=() objects=()
    src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
    archive=${ARGUS_ZIP:-${MAME_ROMS:?Set MAME_ROMS or ARGUS_ZIP}/argus.zip}
    build=$(mktemp -d)
    trap 'rm -rf -- "$build"' EXIT
    archive=$(realpath -- "$archive")
    program "$archive" ag_0{2..5}.bin > "$build/program.bin"
    printf '%s  %s\n' 0c6db1f331fb856f77e4cdd8c36535da4aa13a7811d2e5f6138e325fae5642f7 "$build/program.bin" | sha256sum --check --status
    cd "$src"
    if [[ ${1:-} == --board ]]; then
        shift
        if [[ ${ARGUS_YM_DIV:-8} != 8 || ${1:-} == --map || ${1:-} == --map-flip ]]; then
            echo "Board mode uses H1 and the CPU flip latch" >&2
            return 2
        fi
        board=(-DARGUS_BOARD ../../model/jtargus_board.v)
        set -- --sound --video "$@"
    fi
    if [[ ${1:-} == --sound ]]; then
        shift
        prepare_sound
    fi
    if [[ ${1:-} == --video || ${1:-} == --objects ]]; then
        mode=$1
        shift
        program "$archive" ag_0{9..6}.bin > "$build/objects.bin"
        printf '%s  %s\n' 928e147136a8f5f9f9f1902ad0bd43304e576ed14d0b8c02de7ae7465d5f2afd "$build/objects.bin" | sha256sum --check --status
        objects=(-DARGUS_OBJECTS -CFLAGS -DARGUS_OBJECTS ../../model/jtargus_{obj_ref,objaddr,objpair,objrom}.v)
        if [[ $mode == --video ]]; then
            program "$archive" ag_10.bin > "$build/text.bin"
            program "$archive" ag_17.bin > "$build/tiles.bin"
            printf '%s  %s\n' 534c0c2405025f726990069b73174e516f7d1e717ee5abef7fb33580597c1b1c "$build/text.bin" 8b2468e7abc09bed362ab195b069a256af33c070466d2fb8d22610b5563f4c12 "$build/tiles.bin" | sha256sum --check --status
            objects+=(-DARGUS_VIDEO -CFLAGS -DARGUS_VIDEO ../../model/jtargus_{video_ref,layers,text,txram,bg1,palette}.v ../../hdl/jtargus_{priority,adder}.v "$JTFRAME/hdl/ram/jtframe_dual_ram.v")
            if [[ ${1:-} != --map* ]]; then set -- --map-dip "$@"; fi
        fi
    fi
    if [[ ${1:-} =~ ^--map(-dip)?(-flip)?$ ]]; then
        if [[ $1 == --map-dip* ]]; then
            export_netlist
            python3 control_netlist.py "$build/argus.xml" "$mode"
        fi
        python3 ../map/rom_vectors.py "$archive" "$build/map.bin" --boot
        map=("$build/map.bin" "$1")
        shift
    fi
    verilator --quiet --assert --cc --exe --build -j 4 --Mdir "$build/obj" --top-module boot \
        boot.sv "${board[@]}" "${sound[@]}" "${objects[@]}" ../../hdl/jtargus_{bus,ctrl,objdma,irq,main}.v \
        ../../model/jtargus_{flip,timer,bg0,map}.v "$JTFRAME"/hdl/{jtframe_edge.v,cpu/jtframe_z80.v,cpu/jtframe_z80wait.v,cpu/t80/T80s.v,ram/jtframe_ram.v} "$src/test.cpp"
    if (( $# == 0 )); then
        if (( ${#objects[@]} )); then set -- 4 270 dma; else set -- 4 270 play; fi
    fi
    cd "$build"
    "$build/obj/Vboot" "$build/program.bin" "$@" "${map[@]}"
}

export_netlist() {
    if [[ ! -s "$build/argus.xml" ]]; then
        kicad-cli sch export netlist --format kicadxml -o "$build/argus.xml" ../../sch/argus/argus.kicad_sch
    fi
}

prepare_sound() {
    local jt12=${JT12:-"$JTROOT/modules/jt12"} div=${ARGUS_YM_DIV:-8}
    case "$div" in
        3|4|6|8) ;;
        *) echo "Expected ARGUS_YM_DIV=3, 4, 6 or 8" >&2; return 2 ;;
    esac
    export_netlist
    python3 sound_netlist.py "$build/argus.xml" "$archive" "$build/ag01.hex"
    sed -nE "s|^    - (.*[.]v)$|$jt12/hdl/\1|p" "$jt12/cfg/jt03.yaml" > "$build/sound.f"
    sed -nE "s|^    - (.*[.]v)$|$jt12/jt49/hdl/\1|p" "$jt12/cfg/jt49.yaml" >> "$build/sound.f"
    sound=("-DARGUS_YM_DIV=$div" sound.sv ../../hdl/jtargus_{sound,sndbus}.v -f "$build/sound.f")
}

program() {
    local rom file=$1
    shift
    for rom in "$@"; do
        local entry
        entry=$(unzip -Z1 "$file" | grep -Ei "(^|/)${rom//./[.]}$")
        unzip -p "$file" "$entry"
    done
}

main "$@"
