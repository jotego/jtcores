#!/bin/bash

eval `jtframe cfgstr 1943 --target=mist --output=bash`
dd if=rom.bin of=audio_lo.bin iflag=skip_bytes skip=$(( JTFRAME_HEADER + 320*512 )) count=32
dd if=rom.bin of=audio_hi.bin iflag=skip_bytes skip=$(( JTFRAME_HEADER + 352*512 )) count=32

jtsim $*
