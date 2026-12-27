#!/bin/bash
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Regenerates the MAME reference run of the jtpole_sound bench.
# usage: mkref.sh [output dir, default ref/ next to this script]
# Writes snd.txt, snd.txt.52, snd.txt.54 and mame.wav. They come from the
# copyrighted game ROMs: never commit them.
# MAME: $MAME, default ~/mame/kcpu/mame (0.289, it has polepos). The ROMs
# come from MAME's rompath; $JTROOT/rom/polepos.rom from `jtframe mra pole`.
set -e
HERE=$(dirname $(realpath $0))
OUT=$(realpath -m ${1:-$HERE/ref})
MAME=${MAME:-~/mame/kcpu/mame}
ROM=$JTROOT/rom/polepos.rom
[ -f "$ROM" ] || { echo "$ROM not found. Run jtframe mra pole"; exit 1; }
W=$OUT/mame_snd
rm -rf $W; mkdir -p $W/nv $W/cfg
cd $W
# -sound none gives an empty WAV: use -sound sdl with the dummy SDL driver
env -u DISPLAY -u WAYLAND_DISPLAY SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy \
    F54=1200,2300 MCU=1 NF=2400 LOG=$W/lua.log \
    timeout 15m $MAME polepos -video none -sound sdl -samplerate 48000 \
    -wavwrite $OUT/mame.wav -nothrottle -skip_gameinfo -autoboot_delay 0 \
    -nvram_directory $W/nv -cfg_directory $W/cfg -debug -debugger none -log \
    -autoboot_script $HERE/polesnd.lua > mame.log 2>&1 || {
    echo "MAME failed (exit $?). See $W/mame.log"; exit 1; }
F54=1200,2300 python3 $HERE/mksnd.py error.log lua.log $ROM $OUT/snd.txt
cd $OUT; rm -rf $W
ls -l $OUT
