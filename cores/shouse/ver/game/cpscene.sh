#!/bin/bash
# Copies a save file from MiSTer to a scene folder
# MRHOST holds the MiSTer host name

if [ -z "$MRHOST" ]; then
	echo "Define the MiSTer host name in MRHOST"
	exit 1
fi

DST=scenes/$1
if [ -d $DST ]; then
	mv $DST/dump.bin $DST/old
else
	mkdir -p $DST
fi

scp "$MRHOST":/media/fat/config/nvram/Splatter*.nvm $DST/dump.bin
