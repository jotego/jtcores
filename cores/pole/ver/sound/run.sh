#!/bin/bash
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Replay of a MAME polesnd.lua run into jtpole_sound with Verilator
# usage: run.sh <work-dir> <stimulus file> [verilog macros]
# The work dir gets snd.raw, frames.txt and dac.txt (see test.v); compare.py
# analyses them. OVR=<dir>: files in that folder replace those of gather.f
# with the same name (mutation tests).
set -e
WORK=$1; STIM=$(realpath $2); shift 2
HERE=$(dirname $(realpath $0))
mkdir -p "$WORK"; cd "$WORK"
ln -sf $JTROOT/rom/polepos.rom .
ln -sf $STIM snd.txt
FILES=""
for f in $(envsubst < $HERE/gather.f); do
    b=$(basename $f)
    if [ -n "$OVR" ] && [ -f "$OVR/$b" ]; then FILES="$FILES $OVR/$b"; else FILES="$FILES $f"; fi
done
verilator --binary --timescale 1ns/1ps -Wno-fatal -Wno-WIDTH -DSIMULATION "$@" -O3 \
    --top-module test -Mdir obj_dir $HERE/test.v $FILES > build.log 2>&1 \
    || { cat build.log; exit 1; }
obj_dir/Vtest > sim.log
tail -n 4 sim.log
