#!/bin/bash -e
# jtz8000 bring-up bench. Usage: sim.sh [-w waits] [-c cendiv (>=2)] [-l oklat]
# Needs: jtframe (JTFRAME set by setprj.sh), asl, p2bin, iverilog
cd $(dirname $0)
MACROS=
while [ $# -gt 0 ]; do
    case $1 in
        -w) shift; MACROS="$MACROS -DWAITS=$1";;
        -c) shift; MACROS="$MACROS -DCENDIV=$1";;
        -l) shift; MACROS="$MACROS -DOKLAT=$1";;
        *) echo "Unknown argument $1"; exit 1;;
    esac
    shift
done
jtframe ucode jtz8000 z8002 > ucode.log || { cat ucode.log; exit 1; }
asl -q -cpu z8002 -L test.asm -o test.p > /dev/null
p2bin -q test.p test.bin > /dev/null
HDL=../../hdl
iverilog -g2005 -DSIMULATION $MACROS -o sim.vvp -I. -I$HDL test.v \
    $HDL/jtz8000.v $HDL/jtz8000_{core,ctrl,bus,regs,alu,ucode,cenwrap}.v
vvp -n sim.vvp | tee sim.log
grep -q ^PASS sim.log || { echo "bench FAIL"; exit 1; }
python3 -I check.py test.lst trace.txt $MACROS
python3 -I dab.py
