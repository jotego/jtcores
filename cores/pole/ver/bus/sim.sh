#!/bin/bash -e
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# Unit bench of jtpole_sub + jtpole_bus (Verilator). See cores/pole/doc/bus.md.
# Usage: sim.sh [-l romlat] [-k] [-t] [-s] [test...]
#   tests: ram1 ram2 share wait1 wait2 nvi nvipriv ic25 boot:<set> boots
#          (boots = boot of every set in $ROM; default: all of them)
#   -l n   ROM latency in clk (default 16)
#   -k     keep going after a failing test
#   -t     write instruction traces (POLE_TRACE): work_trace/sub1.trace, sub2.trace
#   -s     latency stalls are allowed (latency sweeps): STALL, out-of-phase and
#          lost-time (ovf) lines do not fail; data errors still do
# A test fails without a PASS line or with any ERROR, halted, overflow or
# (without -s) STALL line in its log.
# Needs: setprj.sh sourced (JTROOT, JTFRAME), verilator, asl, p2bin.
# boot needs $ROM/<set>.rom (jtframe mra pole). HDL=<dir> replaces
# cores/pole/hdl (mutation tests), WORK=<dir> the work folder.

HERE=$(cd $(dirname $0); pwd)
ROMLAT=16
KEEP=
TRACE=
STALLOK=
TESTS=()
while [ $# -gt 0 ]; do
    case $1 in
        -l) shift; ROMLAT=$1;;
        -k) KEEP=1;;
        -s) STALLOK=1;;
        -t) TRACE=-DPOLE_TRACE; WORK=${WORK:-$HERE/work_trace};;
        -h|--help) sed -n 2,15p $0; exit 0;;
        -*) echo "Unknown argument $1"; exit 1;;
        *) TESTS+=($1);;
    esac
    shift
done
if [ -z "$JTROOT" -o -z "$JTFRAME" ]; then
    echo "Source setprj.sh first"; exit 1
fi
SETS=$(cd $ROM 2>/dev/null && ls *.rom 2>/dev/null | sed 's/\.rom$//' | sort)
[ ${#TESTS[@]} = 0 ] && TESTS=(ram1 ram2 share wait1 wait2 nvi nvipriv ic25 boots)
EXP=()
for t in ${TESTS[@]}; do
    if [ $t = boots ]; then
        for s in $SETS; do EXP+=(boot:$s); done
    else
        EXP+=($t)
    fi
done

WORK=${WORK:-$HERE/work}
mkdir -p $WORK
cd $WORK
HDL=${HDL:-$JTROOT/cores/pole/hdl}
Z8K=$JTROOT/modules/jtz8000/hdl

# generated files: microcode and the register block
jtframe ucode jtz8000 z8002 > ucode.log 2>&1 || { cat ucode.log; exit 1; }
(cd $JTROOT && jtframe mmr pole > $WORK/mmr.log 2>&1) || { cat mmr.log; exit 1; }
if [ $HDL != $JTROOT/cores/pole/hdl ]; then
    cp -n $JTROOT/cores/pole/hdl/jtpole_vmmr_mmr.v $HDL/ 2>/dev/null || true
fi

# firmware: big-endian bytes to 16-bit words
bin2hex() {
    python3 -I -c '
import sys
d=open(sys.argv[1],"rb").read()
d=d+b"\xff"*(0x8000-len(d))
with open(sys.argv[2],"w") as f:
    for i in range(0,0x8000,2): f.write("%02x%02x\n"%(d[i],d[i+1]))' $1 $2
}
for f in ram share wait nvi ic25 nvioff; do
    for c in 1 2; do
        asl -q -cpu z8002 -D CPU=$c -i $HERE/fw -L -olist $f$c.lst $HERE/fw/$f.asm -o $f$c.p > /dev/null
        p2bin -q $f$c.p $f$c.bin > /dev/null
        bin2hex $f$c.bin $f$c.hex
    done
done

# real ROMs from the .rom file: SDRAM words are little endian, D15-8 = even
# byte. Prints the ic25 bit of the header
romhex() {
    python3 -I -c '
import sys
d=open(sys.argv[1],"rb").read()
for name,off in (("sub1",0x4000),("sub2",0xC000)):
    with open(sys.argv[2]+"_"+name+".hex","w") as f:
        for i in range(0x4000): f.write("%02x%02x\n"%(d[8+off+2*i+1],d[8+off+2*i]))
print((d[0]>>1)&1)' $1 $2
}

if [ ! -x obj_dir/Vtest -o -n "$(find $HDL $Z8K $HERE/test.v -newer obj_dir/Vtest 2>/dev/null)" ]; then
    verilator --binary --timing -j 8 -O2 --top-module test -DSIMULATION $TRACE \
        -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD -Wno-INITIALDLY -Wno-MULTIDRIVEN \
        -I$WORK -I$Z8K -I$HDL \
        $HERE/test.v $HDL/jtpole_sub.v $HDL/jtpole_bus.v $HDL/jtpole_tstate.v \
        $HDL/jtpole_vmmr_mmr.v \
        $Z8K/jtz8000_dual.v $Z8K/jtz8000_core.v $Z8K/jtz8000_ctrl.v $Z8K/jtz8000_bus.v \
        $Z8K/jtz8000_regs.v $Z8K/jtz8000_alu.v $Z8K/jtz8000_ucode.v $Z8K/jtz8000_cenwrap.v \
        > build.log 2>&1 || { tail -40 build.log; exit 1; }
fi

BAD="ERROR|halted|overflow|out of phase|STALL"
# with -s, the lines that only report a moved CPU phase are ignored
IGN="^$"
[ -n "$STALLOK" ] && IGN="STALL|out of phase|overflow|lost CPU time"
rc=0
for t in ${EXP[@]}; do
    tt=$t
    case $t in
        ram1|ram2) args="+rom1=ram1.hex +rom2=ram2.hex +frames=90";;
        share)     args="+rom1=share1.hex +rom2=share2.hex +frames=40";;
        wait1|wait2) args="+rom1=wait1.hex +rom2=wait2.hex +frames=20";;
        nvi)       args="+rom1=nvi1.hex +rom2=nvi2.hex +frames=40";;
        nvipriv)   args="+rom1=nvi1.hex +rom2=nvioff2.hex +frames=40";;
        ic25)      args="+rom1=ic251.hex +frames=20 +ic25=1";;
        boot:*)
            s=${t#boot:}
            [ -e $ROM/$s.rom ] || { echo "Missing $ROM/$s.rom"; exit 1; }
            ic=$(romhex $ROM/$s.rom $s)
            args="+rom1=${s}_sub1.hex +rom2=${s}_sub2.hex +frames=400 +ic25=$ic"
            tt=boot;;
        *) echo "Unknown test $t"; exit 1;;
    esac
    log=${t/:/_}.log
    ./obj_dir/Vtest +test=$tt +romlat=$ROMLAT $args > $log 2>&1 || true
    [ -n "$TRACE" ] && cp -f nvi.log ${t/:/_}.nvi.log 2>/dev/null
    echo "== $t"
    grep -E "^(PASS|FAIL)|ERROR|STALL|halted|jtpole_|loop|wait states|collision|shadow|NVI|Z80:|0006" $log | head -40
    if ! grep -q "^PASS" $log || grep -vE "$IGN" $log | grep -qE "$BAD"; then
        echo "FAIL $t (see $WORK/$log)"
        rc=1
        [ -z "$KEEP" ] && break
    fi
done
exit $rc
