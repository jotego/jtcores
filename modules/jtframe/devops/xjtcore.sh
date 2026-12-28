#!/bin/bash
# usage:
# xjtcore <corename> [--debug] target-names...
set -e

SEED_TRIALS=${JTFRAME_SEED_TRIALS:-4}
if [[ ! "$SEED_TRIALS" =~ ^[1-9][0-9]*$ ]]; then
    echo "JTFRAME_SEED_TRIALS must be a positive integer" >&2
    exit 1
fi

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
    for TARGET in $*; do
        if jtframe cfgstr $CORENAME --target=$TARGET --output bash | grep -q '^export JTFRAME_SKIP='; then
            echo "Skipping $CORENAME for $TARGET because of JTFRAME_SKIP"
            continue
        fi
        if [ $TARGET != pocket ]; then SKIPPOCKET=--skipPocket; else unset SKIPPOCKET; fi
        jtframe mra $NODBG --skipROM $SKIPPOCKET $CORENAME
        echo "Compiling for $TARGET"
        SEED_RC=0
        jtutil seed --max-trials "$SEED_TRIALS" $CORENAME -$TARGET $NODBG --nolinter || SEED_RC=$?
        if [ "$TARGET" = mister ]; then
            "$JTFRAME/devops/save-reports.sh" "$CORENAME" "$TARGET" || echo "WARNING: Quartus reports not saved"
        fi
        # Stash a self-contained, rebuildable mirror of everything fed to
        # Quartus (generated sources, every file the .qip/.qsf chains reference
        # - recursively, Tcl path forms included - and the SEARCH_PATH dirs the
        # `includes resolve through). The tree mirrors the repo layout, so the
        # .qpf opens in a plain Quartus. Best-effort by design.
        BUILDDIR=$CORES/$CORENAME/seed/$TARGET
        GENDIR=$JTROOT/gen/$CORENAME/$TARGET
        bash $JTFRAME/devops/stash_sources.sh "$JTROOT" "$BUILDDIR" "$GENDIR" || true
        # recover hard disk space
        rm -rf "$BUILDDIR" $CORES/$CORENAME/$TARGET
        # re-raise the seed/Quartus result now that gen sources are stashed
        [ "$SEED_RC" -eq 0 ] || exit "$SEED_RC"
    done
fi
