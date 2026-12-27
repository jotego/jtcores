#!/bin/bash
# Compares jtmb88 against a full MAME trace (see README.md)
# usage: run.sh <rom.bin> <records.txt> <work-dir> [SI level]
# RTL=<file> replaces hdl/jtmb88.v
set -e
ROM=$(realpath "$1"); REC=$(realpath "$2"); WORK=$3; SI=${4:-1}
HERE=$(dirname $(realpath $0))
mkdir -p "$WORK"; cd "$WORK"
od -An -v -tx1 -w1 "$ROM" | tr -d ' ' > rom.hex
ln -sf "$REC" trace.hex
verilator --binary --timescale 1ns/1ps -Wno-fatal -Wno-WIDTH -DSIMULATION -DSIVAL=$SI \
    --top-module test -Mdir obj_dir "$HERE/test.v" "${RTL:-$HERE/../../hdl/jtmb88.v}" \
    "$JTFRAME/hdl/ram/jtframe_prom.v" > build.log 2>&1 || { cat build.log; exit 1; }
obj_dir/Vtest > sim.log
grep -v '^- ' sim.log | tail -n 4
grep -q PASS sim.log
