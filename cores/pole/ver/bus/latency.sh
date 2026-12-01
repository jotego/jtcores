#!/bin/bash
# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
# ROM latency sweep: share and ram1 must pass for every latency (stalls allowed).
# Usage: latency.sh [latencies...]   (default 16 24 32 40 48 56 64 72 80 88 96)
HERE=$(cd $(dirname $0); pwd)
LATS=${@:-16 24 32 40 48 56 64 72 80 88 96}
export WORK=${WORK:-$HERE/work_lat}
mkdir -p $WORK
rc=0
for l in $LATS; do
    $HERE/sim.sh -s -k -l $l share ram1 > $WORK/latency_$l.log 2>&1
    r=$?
    # sim.sh prints only the first lines of each log: read the logs themselves
    st=$(for t in share ram1; do
        echo -n "$t: "
        grep -o 'wrapper stalls sub1 [0-9]* sub2 [0-9]*' $WORK/$t.log | sed 's/wrapper stalls //'
    done | paste -sd ';' | sed 's/;/; /g')
    if [ $r = 0 ]; then echo "latency $l: PASS ($st)"; else echo "latency $l: FAIL ($st)"; rc=1; fi
done
exit $rc
