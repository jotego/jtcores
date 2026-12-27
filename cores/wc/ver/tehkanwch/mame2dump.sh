#!/bin/bash -e
# Create the binary files with MAME'script dump.mame
# then run mame2dump.sh to generate a dump.bin file
SCENE=1
if [ ! -z "$1" ]; then
	SCENE="$1"
fi
# Move address bit 10 to bit 0
python3 - fix-raw.bin fix.bin 10 <<'PY'
import sys
data=open(sys.argv[1],"rb").read()
b=int(sys.argv[3])
out=bytearray(len(data))
for i,d in enumerate(data):
    out[(i&~((1<<(b+1))-1))|((i>>b)&1)|((i&((1<<b)-1))<<1)]=d
open(sys.argv[2],"wb").write(out)
PY
mkdir -p scenes/$SCENE
cat pal.bin fix.bin vram.bin objram.bin > scenes/$SCENE/dump.bin
echo "Created scene $SCENE"
# copy most recent snap shot
setname=$(basename $(pwd))
SNAPS=~/.mame/snap/$setname
cp $SNAPS/"$(ls -t $SNAPS | head -n 1)" scenes/$SCENE/ref.png

