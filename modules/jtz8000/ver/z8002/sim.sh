#!/bin/bash -e
# jtz8000 test entry point: functional suite, timing bench, bus bench and
# wrapper bench. See README.md. Source setprj.sh from the repository root first.

HERE=$(cd $(dirname ${BASH_SOURCE[0]}); pwd)
BENCHES=
TESTS=()
STUB=
DUMP=
EXTRA=()
TFILE=()
STRICT=

main() {
	parse_args "$@"
	check_env
	[ -z "$BENCHES" ] && BENCHES=func
	build_testgen
	local rc=0
	for b in $BENCHES; do
		case $b in
			func)   run_bench $HERE/func      func   || rc=1;;
			timing) run_bench $HERE/../timing timing || rc=1;;
			bus)    run_bench $HERE/bus       timing || rc=1;;
			wrap)   run_wrap || rc=1;;
		esac
	done
	exit $rc
}

parse_args() {
	while [ $# -gt 0 ]; do
		case $1 in
			-h|--help) show_help; exit 0;;
			-s|--show) check_env; build_testgen; $TESTGEN list -v "${TFILE[@]}"; exit 0;;
			--summary) check_env; build_testgen; $TESTGEN summary "${TFILE[@]}"; exit 0;;
			--func)    BENCHES="$BENCHES func";;
			--timing)  BENCHES="$BENCHES timing";;
			--bus)     BENCHES="$BENCHES bus";;
			--wrap)    BENCHES="$BENCHES wrap";;
			--all)     BENCHES="func timing bus";;
			--stub)    STUB=1;;
			--strict)  STRICT=1;;
			--tests)   shift; TFILE=(-tests $(realpath $1));;
			--dump)    DUMP=1;;
			-D*)       EXTRA+=("$1");;
			-*) echo "Unsupported argument $1"; exit 1;;
			*)  TESTS+=("$1");;
		esac
		shift
	done
}

show_help() {
	cat<<EOF
Usage: sim.sh [options] [names]

Runs the jtz8000 functional tests listed in tests.yaml. With names, only
those tests run. For --timing and --bus, names select the entries whose
name contains them (e.g. ADD_IR, DIV, RESET).

  -s, --show     list the tests with their group and status
  --summary      done/todo counts per group and form coverage
  --func         functional suite (default)
  --timing       timing bench (../timing), against zilog_cycles.csv
  --bus          bus-sequence bench (bus/), with and without WAIT
  --wrap         functional suite through jtz8000 and jtz8000_dual with
                 slow memory at CEN_DIV=4, and jtz8000 with OKLAT=0 (wrap/)
  --all          functional, timing and bus benches
  --stub         run against the behavioural stub (bench self-test)
  --strict       XOK (a todo test that passes) fails the run, as in simunit
  --tests FILE   use FILE instead of tests.yaml (sets which forms are done)
  --dump         write test.lxt
  -DMACRO[=v]    extra Verilog macro (VERBOSE_TODO, FUNC_WAIT=1, TIGHT_DIN,
                 STUB_BUG=n, OKLAT=n...)
  -h, --help     this screen

Results: ok, FAIL, todo (marked todo and failing, with the reason), XOK
(marked todo but passing: change its status to done).
EOF
}

check_env() {
	if [ -z "$JTROOT" -o -z "$JTFRAME" ]; then
		echo "JTROOT and JTFRAME are not set: source setprj.sh from the repository root"
		exit 1
	fi
	if [ ! -d "$JTROOT/modules/jtz8000" ]; then
		echo "JTROOT=$JTROOT does not contain modules/jtz8000"
		exit 1
	fi
}

build_testgen() {
	[ -n "$TESTGEN" ] && return
	TESTGEN=$(mktemp -d)/jtz8000test
	(cd $HERE/../../testgen && go build -o $TESTGEN .)
	trap "rm -rf $(dirname $TESTGEN)" EXIT
}

# run_bench <folder> <prepare kind> [macros]
# It works in a scratch folder, so it never touches the bench folders that a
# parallel simunit run may be using.
run_bench() {
	local dir=$1 kind=$2
	shift 2
	local work=$(mktemp -d)
	local prep=(-o $work/gen "${TFILE[@]}")
	[ -n "$STUB" ] && prep+=(-stub)
	$TESTGEN prepare "${prep[@]}" $kind "${TESTS[@]}" || { rm -rf $work; return 1; }
	local srcs macros=(-DSIMULATION "$@")
	[ -z "$STRICT" ] && macros+=(-DALLOW_XOK)
	if [ -n "$STUB" ]; then
		srcs=$HERE/stub/jtz8000_stub.v
		macros+=(-DJTZ_STUB)
	else
		# the bench folder's own gen/ is left out of the include path
		envsubst < $dir/gather.f | grep -v hex$ | grep -v "^+incdir+.*/gen$" > $work/gather.f
		srcs="-f $work/gather.f"
	fi
	[ -n "$DUMP" ] && macros+=(-DDUMP)
	iverilog -g2012 $dir/test.v $srcs -I$HERE/inc -I$work/gen -I$JTFRAME/ver/inc -s test -o $work/sim \
		"${macros[@]}" "${EXTRA[@]}" || { rm -rf $work; return 1; }
	(cd $work && ./sim -lxt) | tee $work/sim.log
	local ok=0
	grep -q "^PASS" $work/sim.log && ok=1
	[ -n "$DUMP" ] && cp $work/test.lxt $dir/ 2>/dev/null
	rm -rf $work
	[ $ok = 1 ]
}

run_wrap() {
	if [ -n "$STUB" ]; then echo "the wrapper bench needs the RTL"; return 1; fi
	run_bench $HERE/wrap func -DJTZ_WRAP && run_bench $HERE/wrap func -DJTZ_DUAL &&
		run_bench $HERE/wrap func -DJTZ_WRAP_FAST
}

main "$@"
