#!/bin/bash
# Rebuilds the inputs of the trace comparison from a MAME run of polepos.
# Needs MAME 0.264 or later and the polepos and namco5x ROM sets.
# usage: mktrace.sh <program> <work-dir>
#   program: 51, 52, 53, 54 (Namco customs) or ex<seed> (exerciser.py into
#            the 54XX socket, for example ex1)
# Writes <work-dir>/rom.bin and <work-dir>/records.txt, the inputs of run.sh.
# Environment: MAME (default mame), ROMS (default ~/.mame/roms), NF frames to
# run (default 1500), COIN frame of the coin insertion (default 1000, 0: none),
# KEEP=1 keeps the MAME trace log.
set -e
PRG=$1
WORK=$2
if [ -z "$PRG" -o -z "$WORK" ]; then
    sed -n '2,11p' "$0" | cut -c3-
    exit 1
fi
HERE=$(dirname $(realpath $0))
MAME=${MAME:-mame}
ROMS=${ROMS:-$HOME/.mame/roms}
mkdir -p "$WORK"
WORK=$(realpath "$WORK")
ROMPATH=$ROMS
SI=0
EXER=
# BP is the address of an early instruction, where the trace starts
case "$PRG" in
    51) MCU=51; BP=7e;;
    52) MCU=52; BP=17; SI=1;;
    53) MCU=53; BP=7;;
    54) MCU=54; BP=6;;
    ex*)
        MCU=54; BP=40; EXER=1
        mkdir -p "$WORK/rp/namco54"
        python3 "$HERE/exerciser.py" "$WORK/rp/namco54/54xx.bin" "${PRG#ex}"
        cp "$WORK/rp/namco54/54xx.bin" "$WORK/rom.bin"
        # MAME warns about the checksum and runs it
        ROMPATH="$WORK/rp;$ROMS";;
    *) echo "Unknown program $PRG"; exit 1;;
esac
if [ -z "$EXER" ]; then
    if [ -f "$ROMS/namco$MCU/${MCU}xx.bin" ]; then
        cp "$ROMS/namco$MCU/${MCU}xx.bin" "$WORK/rom.bin"
    else
        unzip -p "$ROMS/namco$MCU.zip" "*${MCU}xx.bin" > "$WORK/rom.bin"
    fi
fi
if [ $(stat -c %s "$WORK/rom.bin") != 1024 ]; then
    echo "Cannot get ${MCU}xx.bin from $ROMS"
    exit 1
fi

rm -f "$WORK/trace.log"
MCU=$MCU BP=$BP NF=${NF:-1500} COIN=${COIN:-1000} TF="$WORK/trace.log" \
MAMEDBG_SCRIPT="$HERE/trace5x.lua" MAMEDBG_TIMEOUT=290 MAMEDBG_LOG="$WORK/mamedbg.log" \
env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
timeout 5m "$MAME" polepos -rompath "$ROMPATH" -video none -sound none -window -nothrottle \
    -debug -debugger none -autoboot_delay 0 -autoboot_script "$JTFRAME/mame/mamedbg.lua" \
    > "$WORK/mame.log" 2>&1 || { tail "$WORK/mame.log"; exit 1; }
python3 "$HERE/trace2hex.py" "$WORK/trace.log" "$WORK/records.txt"
if [ -z "$KEEP" ]; then rm -f "$WORK/trace.log"; fi
echo "Compare it with: $HERE/run.sh $WORK/rom.bin $WORK/records.txt $WORK/run $SI"
