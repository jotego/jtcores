#!/bin/bash
# creates the MCU dump
eval `jtframe cfgstr kunio --target=mist --output=bash`
dd if=rom.bin of=mcu.bin ibs=256 obs=256 iflag=skip_bytes skip=$(( JTFRAME_HEADER + 0xc8000 )) count=8
jtsim "$@"
