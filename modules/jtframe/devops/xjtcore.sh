#!/bin/bash
# usage:
# xjtcore <corename> [--debug] target-names...
set -e

git config --global --add safe.directory /jtcores
cd /jtcores
export JTROOT=$(pwd)
export JTFRAME=$JTROOT/modules/jtframe

source $JTFRAME/bin/setprj.sh > /dev/null
export PATH=$PATH:/usr/local/go/bin

# 1st argument is the core name
CORENAME=$1
shift
# next argument can enable debug mode; release mode (--nodbg) is the default
NODBG=--nodbg
if [ $1 = --debug ]; then
    NODBG=
    shift
fi

if [ -z "$BETAKEY" ]; then
    BETAKEY=$(head -c 32 /dev/urandom | xxd -p -c 64)
    echo "WARNING: remote compilation with no beta key. Assigning random one"
fi

export JTUTIL=/jtutil
mkdir $JTUTIL
echo -n "$BETAKEY" | xxd -r -p > $JTUTIL/beta.bin
ls -l $JTUTIL/beta.bin


if [ -e $CORES/$CORENAME/cfg/macros.def ]; then
    # Beta key is enabled for cores listed in beta.yaml
    FAILED=
    for TARGET in $*; do
        if jtframe cfgstr $CORENAME --target=$TARGET --output bash | grep -q '^export JTFRAME_SKIP='; then
            echo "Skipping $CORENAME for $TARGET because of JTFRAME_SKIP"
            continue
        fi
        if [ $TARGET != pocket ]; then SKIPPOCKET=--skipPocket; else unset SKIPPOCKET; fi
        STATUS=0
        echo "Compiling for $TARGET"
        jtframe mra $NODBG --skipROM $SKIPPOCKET $CORENAME &&
            jtutil seed --max-trials 8 $CORENAME -$TARGET $NODBG --nolinter || STATUS=$?
        if [ $STATUS != 0 ]; then
            echo "ERROR: $CORENAME failed for $TARGET"
            FAILED="$FAILED $TARGET"
            rm -rf $JTROOT/release/$TARGET
        fi
        $JTFRAME/devops/save-reports.sh $CORENAME $TARGET || echo "WARNING: Quartus reports not saved"
        # recover hard disk space
        rm -rf $CORES/$CORENAME/$TARGET $CORES/$CORENAME/seed/$TARGET
    done
    if [ -n "$FAILED" ]; then
        echo "ERROR: $CORENAME failed for$FAILED"
        exit 1
    fi
fi
