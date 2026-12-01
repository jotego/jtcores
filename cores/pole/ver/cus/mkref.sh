#!/bin/bash
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerates the MAME reference logs of the jtpole_cus bench.
# usage: mkref.sh [output dir, default ref/ next to this script]
# Writes play.txt, play.txt.52, play.txt.54 and dsw.txt. They come from the
# copyrighted game ROMs: never commit them.
# MAME: $MAME, default ~/mame/kcpu/mame (0.289, it has polepos). The ROMs
# come from MAME's rompath; $JTROOT/rom/polepos.rom from `jtframe mra pole`.
set -e
HERE=$(dirname $(realpath $0))
OUT=$(realpath -m ${1:-$HERE/ref})
MAME=${MAME:-~/mame/kcpu/mame}
ROM=$JTROOT/rom/polepos.rom
[ -f "$ROM" ] || { echo "$ROM not found. Run jtframe mra pole"; exit 1; }
mkdir -p $OUT

# runs MAME in its own folder: run <name> <env assignments...>
run() {
    local name=$1; shift
    local W=$OUT/mame_$name
    rm -rf $W; mkdir -p $W/nv $W/cfg
    ( cd $W; env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
        LOG=$W/lua.log "$@" timeout 10m $MAME polepos -video none -sound none -nothrottle \
        -skip_gameinfo -autoboot_delay 0 -nvram_directory $W/nv -cfg_directory $W/cfg \
        -debug -debugger none -log -autoboot_script $HERE/pole06.lua > mame.log 2>&1 ) || {
        echo "MAME run $name failed (exit $?). See $W/mame.log"; exit 1; }
}

run play MCU=1 COIN=700 GAS=760 STEER=1500 SRATE=3 EXTRA=1670 NF=1780 & P1=$!
run dsw DSWA=35 DSWB=C6 COIN=300 GAS=0 STEER=0 NF=330 & P2=$!
wait $P1; wait $P2
python3 $HERE/mklog.py $OUT/mame_play/error.log $OUT/mame_play/lua.log $ROM $OUT/play.txt
python3 $HERE/mklog.py $OUT/mame_dsw/error.log  $OUT/mame_dsw/lua.log  $ROM $OUT/dsw.txt
rm -rf $OUT/mame_play $OUT/mame_dsw
ls -l $OUT
