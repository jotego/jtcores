#!/bin/bash
# Run either MiSTer CPS game RTL against synthetic CPU programs.
set -eo pipefail

suite=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$suite/../../../.." && pwd)
core=${1:-cps1}
set --
source "$repo/setprj.sh" > /dev/null

build=$(mktemp -d)
trap 'rm -rf -- "$build"' EXIT
cd "$build"

case $core in
    cps1)   cpp_flags=() ;;
    cps15)
        cpp_flags=(-CFLAGS -DCPS15_TEST)
        "${CXX:-c++}" -O2 "$MODULES/jtdsp16/cc/dsp16as.cc" -o dsp16as
        ./dsp16as "$suite/qsound.asm"
        ;;
    *) echo "Usage: $0 [cps1|cps15]" >&2; exit 2 ;;
esac
jtframe cfgstr "$core" -t mister -o verilator > macros.f
if [[ "$core" = cps1 ]]; then jtframe mra cps1 --skipMRA --skipROM --skipPocket; fi
jtframe mem "$core" -t mister --local
jtframe files sim "$core" -t mister --local -m VERILATOR
for file in "$MODULES/fx68k/hdl/"{micro,nano}rom.mem "$CORES/cps1/hdl/pal_lut.hex"; do
    ln -s -- "$file" .
done

if ! verilator --cc --exe --build -j "${JOBS:-4}" -Wno-fatal --top-module top \
    -f macros.f -f game.f +define+SIMULATION +define+LOADROM \
    -I"$JTFRAME/hdl/inc" -I"$CORES/cps1/hdl" -I"$CORES/cps2/hdl" -I"$CORES/cps15/hdl" "${cpp_flags[@]}" \
    "$suite/top.sv" "$suite/test.cpp" > build.log 2>&1; then
    tail -100 build.log
    exit 1
fi
./obj_dir/Vtop
