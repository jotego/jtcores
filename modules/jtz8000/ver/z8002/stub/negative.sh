#!/bin/bash
# Negative controls for the benches: each defect injected in the stub must
# make the named benches fail. Run from ver/z8002 with setprj.sh sourced.
cd $(dirname ${BASH_SOURCE[0]})/..
fail=0
# the stub only implements the first instructions: mark only their tests done
STUBTESTS=$(mktemp --suffix=.yaml)
trap "rm -f $STUBTESTS" EXIT
SEED="ld_r_im ld_r_r ld_keeps_flags ldb_r_im ld_r_ir ld_r_da ld_r_x ld_ir_r ld_da_r ld_x_r add_r_r add_r_im add_r_ir add_r_da add_r_x jr_cc jr_back jp_cc_da illegal_halt"
awk -v seed=" $SEED " '
	/^[a-z0-9_]+:[ ]*$/ { name=substr($1,1,length($1)-1) }
	/^  status: done/ { next }
	{ print }
	/^  group: / && index(seed, " " name " ") { print "  status: done" }
' tests.yaml > $STUBTESTS
# bug  benches that must fail
# a defect is caught when the bench ran and reported FAIL; a build error is not
caught() {
	local log=$1
	grep -qE "^(functional|timing|bus): " $log && grep -q "^FAIL" $log
}
check() {
	local bug=$1; shift
	local log=$(mktemp)
	for b in "$@"; do
		./sim.sh --stub --tests $STUBTESTS --$b -DSTUB_BUG=$bug > $log 2>&1 || true
		if caught $log; then
			echo "STUB_BUG=$bug: caught by the $b bench"
		elif grep -qE "^(functional|timing|bus): " $log; then
			echo "STUB_BUG=$bug: the $b bench did not catch it"; fail=1
		else
			echo "STUB_BUG=$bug: the $b bench did not run"; tail -5 $log; fail=1
		fi
	done
	rm -f $log
}
LOG=$(mktemp)
./sim.sh --stub --strict --tests $STUBTESTS --all > $LOG 2>&1 || { echo "the clean stub does not pass"; grep -E "FAIL|rror" $LOG | head; rm -f $LOG; exit 1; }
rm -f $LOG
check 1 timing      # LD R,R one T-state longer
check 2 func        # ADD leaves C clear
check 3 bus         # write DS late
check 4 timing bus  # WAIT ignored
check 5 func bus    # store to the wrong address
check 6 bus         # extra transaction
check 7 bus         # capture strobe one step late
check 8 bus         # WAIT sampled at step 6
# RTL control: one step per clock (CEN_DIV=1) must be caught through cdrop
if [ -n "$JTZ_NEG_NORTL" ]; then
	echo "cdrop control skipped (JTZ_NEG_NORTL)"
else
	LOG=$(mktemp)
	./sim.sh --strict -DCEN_DIV=1 -DALLOW_CEN1 ld_r_im > $LOG 2>&1 || true
	if grep -q "^cdrop was high" $LOG && grep -q "^FAIL" $LOG; then
		echo "CEN_DIV=1: caught through cdrop"
	elif grep -q "^functional: " $LOG; then
		echo "CEN_DIV=1: not caught through cdrop"; fail=1
	else
		echo "CEN_DIV=1: the bench did not run"; tail -5 $LOG; fail=1
	fi
	rm -f $LOG
fi
[ $fail = 0 ] && echo "all negative controls caught" || exit 1
