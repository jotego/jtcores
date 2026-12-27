#!/bin/bash
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Full replay with Verilator (-DSIM_BOOT and -DSIM_DSW: short runs)
# usage: run.sh <work-dir> [verilog macros, e.g. -DSTIM=\"dsw.txt\"]
# Default: play.txt, all 1780 frames (about two minutes).
# REF=<dir> holds the MAME logs made by mkref.sh (default ref/ here)
set -e
WORK=$1; shift
HERE=$(dirname $(realpath $0))
REF=$(realpath ${REF:-$HERE/ref})
for f in play.txt play.txt.52 play.txt.54 dsw.txt; do
    [ -f $REF/$f ] || { echo "$REF/$f missing. Run mkref.sh first"; exit 1; }
done
mkdir -p "$WORK"; cd "$WORK"
for f in play.txt play.txt.52 play.txt.54 dsw.txt; do ln -sf $REF/$f .; done
ln -sf $JTROOT/rom/polepos.rom .
verilator --binary --timescale 1ns/1ps -Wno-fatal -Wno-WIDTH -DSIMULATION "$@" \
    --top-module test -Mdir obj_dir $HERE/test.v $(envsubst < $HERE/gather.f) > build.log 2>&1 \
    || { cat build.log; exit 1; }
obj_dir/Vtest > sim.log
grep -v '^-' sim.log | tail -n 9
grep -q PASS sim.log
