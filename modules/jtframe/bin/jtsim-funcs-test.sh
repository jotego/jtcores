#!/bin/bash

source $JTFRAME/bin/jtsim-funcs

main() {
    test_get_macro
    test_has_macro
    test_make_mpeg
    test_verilator_optimization_default
    test_verilator_optimization_long
    test_verilator_optimization_fast
    test_verilator_optimization_override
    test_verilator_make_parallelism
    test_verilator_extra_arguments
    test_verilator_compile_exit_code
    test_verilator_mister_sdram_shift
    test_compare_scene_snapshot_match
    test_compare_scene_snapshot_mismatch
    test_compare_scene_snapshot_size_mismatch
    test_simulation_lock
    if [ "$FAIL" = 1 ]; then
        exit 1
    fi
}

test_verilator_make_parallelism() {
    local bad
    JTFRAME_REGRESSION=1
    unset JTFRAME_SIM_REGRESSION
    local sim_regression
    sim_regression=$(resolve_sim_regression)
    set_simulation_make_jobs "$sim_regression"
    if [ "$MAKEJOBS" != "-j" ]; then
        fail "compiler regression macro disabled normal parallel simulation"
        bad=1
    fi
    JTFRAME_SIM_REGRESSION=1
    sim_regression=$(resolve_sim_regression)
    set_simulation_make_jobs "$sim_regression"
    if [ -n "$MAKEJOBS" ]; then
        fail "explicit simulation scheduler retained parallel make"
        bad=1
    fi
    unset JTFRAME_SIM_REGRESSION
    unset JTFRAME_REGRESSION
    pass "$bad"
}

test_verilator_extra_arguments() {
    local bad
    if ! (SIMULATOR_EXTRA=" --stats"; make_verilator_command) | grep -q -- ' --stats '; then
        fail "-args not passed to Verilator"
        bad=1
    fi
    pass "$bad"
}

test_verilator_compile_exit_code() {
    local bad tmp rc
    tmp=$(mktemp -d)
    (cd "$tmp"; SHOWCMD=; make() { echo "make error"; return 2; }; compile_verilator_sim) > "$tmp/out"
    rc=$?
    if [[ $rc = 0 ]] || ! grep -q "make error" "$tmp/out"; then
        fail "compilation failure returned $rc"
        bad=1
    fi
    if ! (cd "$tmp"; SHOWCMD=; make() { return 0; }; compile_verilator_sim); then
        fail "successful compilation returned an error"
        bad=1
    fi
    if ! (cd "$tmp"; SHOWCMD=echo; make() { return 2; }; compile_verilator_sim); then
        fail "-showcmd tried to compile"
        bad=1
    fi
    rm -rf "$tmp"
    pass "$bad"
}

test_verilator_mister_sdram_shift() {
    local bad tmp c core target shift phase expected
    tmp=$(mktemp -d)
    # core:target:expected JTFRAME_SHIFT after normalization
    for c in gng:mister:0 ktiger:mister:0 wardnr:mister:0 narc:mister:1 ktiger:pocket:0; do
        IFS=: read core target expected <<< "$c"
        if ! jtframe cfgstr $core --target=$target --output=verilator > $tmp/core.def; then
            fail "could not generate $core $target defines"
            bad=1
            continue
        fi
        normalize_verilator_mister_sdram_shift verilator $target $tmp/core.def
        shift=$(sed -n 's/^+define+JTFRAME_SHIFT=//p' $tmp/core.def)
        phase=$(sed -n 's/^+define+JTFRAME_180SHIFT=//p' $tmp/core.def)
        if [ "${shift:-0}" != $expected ]; then
            fail "$core $target: JTFRAME_SHIFT=$shift, expected $expected"
            bad=1
        fi
        if [ $target = mister ] && [ $(( ${shift:-0} ^ ${phase:-0} )) != 0 ]; then
            fail "$core $target: SDRAM phase not neutral (SHIFT=$shift 180SHIFT=$phase)"
            bad=1
        fi
    done
    printf '+define+JTFRAME_SHIFT=1\n' > $tmp/core.def
    normalize_verilator_mister_sdram_shift iverilog mister $tmp/core.def
    if ! grep -Fxq '+define+JTFRAME_SHIFT=1' $tmp/core.def; then
        fail "non-Verilator simulation was normalized"
        bad=1
    fi
    rm -rf $tmp
    pass $bad
}

fail() {
    local msg="$*"
    local test_name=${FUNCNAME[1]}
    printf "%-20s FAIL %s\n" $test_name "$msg"
    FAIL=1
}

pass() {
    local bad="$1"
    if [ ! -z "$bad" ]; then
        return
    fi
    local test_name=${FUNCNAME[1]}
    printf "%-20s PASS\n" $test_name
}

test_has_macro() {
    local bad
    ALLMACROS="a,d=,b=3,MAXFRAME=23,c=4"
    if has_macro not_there; then
        fail "found non existing macro"
        bad=1
    fi
    if ! has_macro MAXFRAME; then
        fail "coult not find MAXFRAME"
        bad=1
    fi
    pass $bad
}


test_get_macro() {
    ALLMACROS="a,d=,b=3,MAXFRAME=23,c=4"
    local bad

    if [ ! -z `get_macro` ]; then
        fail empty case. Got -`get_macro`-
        bad=1
    fi

    if [ ! -z `get_macro a` ]; then
        fail a. Got `get_macro a`
        bad=1
    fi

    if [ ! -z `get_macro d` ]; then
        fail d
        bad=1
    fi

    if [ "`get_macro b`" != 3 ]; then
        fail "b expected 3 got" `get_macro b`
        bad=1
    fi

    if [ "`get_macro MAXFRAME`" != 23 ]; then
        fail "MAXFRAME expected 23 got" `get_macro MAXFRAME`
        bad=1
    fi

    ALLMACROS="JTFRAME_SIM_DIPS=0xf0"
    if [ -z "`get_macro JTFRAME_SIM_DIPS`" ]; then
        fail "Cannot find JTFRAME_SIM_DIPS"
        bad=1
    fi
    pass $bad
}

test_simulation_lock() {
    local bad lock_dir owner err
    local old_dir=$(pwd)
    local tmp=$(mktemp -d)
    lock_dir="$tmp/.jtsim.lock"

    acquire_simulation_lock "$lock_dir" || bad=1
    [ -d "$lock_dir" ] || bad=1
    release_simulation_lock
    [ ! -e "$lock_dir" ] || bad=1

    mkdir "$lock_dir"
    sleep 1 &
    owner=$!
    printf '%s\n' "$owner" > "$lock_dir/pid"
    simulation_process_stamp "$owner" > "$lock_dir/stamp"
    err=$(acquire_simulation_lock "$lock_dir" 2>&1) && bad=1
    [[ "$err" == *"Active simulation PID: $owner"* ]] || bad=1
    wait "$owner"

    acquire_simulation_lock "$lock_dir" || bad=1
    release_simulation_lock
    rmdir "$lock_dir" 2>/dev/null || true
    rmdir "$tmp"
    cd "$old_dir"
    pass $bad
}

test_make_mpeg() {
    local bad test_dir old_dir rate
    test_dir=$(mktemp -d)
    old_dir=$(pwd)
    cd "$test_dir"
    rate=59.64
    echo "$rate" > framerate
    jtutil() { echo "$*" > jtutil.args; }
    make_mpeg
    if [ "$(<jtutil.args)" != "mp4 --rate $rate" ]; then
        fail "did not pass the simulation frame rate"
        bad=1
    fi
    unset -f jtutil
    cd "$old_dir"
    rm -rf "$test_dir"
    pass $bad
}

clear_verilator_optimization() {
    unset ALLMACROS FAST MAXFRAME OPT_FAST OPT_SLOW OPT_GLOBAL
}

check_verilator_opts() {
    local expected_fast="$1"
    local expected_slow="$2"
    local expected_global="$3"
    local bad
    if [ "$OPT_FAST" != "$expected_fast" ]; then
        fail "OPT_FAST expected '$expected_fast' got '$OPT_FAST'"
        bad=1
    fi
    if [ "$OPT_SLOW" != "$expected_slow" ]; then
        fail "OPT_SLOW expected '$expected_slow' got '$OPT_SLOW'"
        bad=1
    fi
    if [ "$OPT_GLOBAL" != "$expected_global" ]; then
        fail "OPT_GLOBAL expected '$expected_global' got '$OPT_GLOBAL'"
        bad=1
    fi
    [ -z "$bad" ]
}

test_verilator_optimization_default() {
    local bad
    clear_verilator_optimization
    set_verilator_optimization
    check_verilator_opts "-O1 -march=native" "-O1 -march=native" \
        "-O1 -march=native" || bad=1
    pass $bad
}

test_verilator_optimization_long() {
    local bad
    clear_verilator_optimization
    ALLMACROS="MAXFRAME=601"
    set_verilator_optimization
    check_verilator_opts "-O2 -march=native" "-O2 -march=native" \
        "-O2 -march=native" || bad=1
    pass $bad
}

test_verilator_optimization_fast() {
    local bad
    clear_verilator_optimization
    ALLMACROS="MAXFRAME=601"
    FAST=1
    set_verilator_optimization
    check_verilator_opts "-O3 -march=native" "-O3 -march=native" \
        "-O3 -march=native" || bad=1
    pass $bad
}

test_verilator_optimization_override() {
    local bad
    clear_verilator_optimization
    OPT_FAST="-Og"
    set_verilator_optimization
    check_verilator_opts "-Og" "-O1 -march=native" "-O1 -march=native" || bad=1
    pass $bad
}

prepare_scene_compare_test() {
    SCENE_TEST_TMP=$(mktemp -d)
    mkdir -p "$SCENE_TEST_TMP/scene"
    SCENE="$SCENE_TEST_TMP/scene/dump.bin"
    touch "$SCENE"
    convert -size 2x2 xc:black "$SCENE_TEST_TMP/scene/snapshot.png"
}

scene_compare_tools_available() {
    command -v identify >/dev/null && command -v convert >/dev/null && command -v compare >/dev/null
}

test_compare_scene_snapshot_match() {
    local bad tmp
    if ! scene_compare_tools_available; then
        pass
        return
    fi
    prepare_scene_compare_test
    tmp="$SCENE_TEST_TMP"
    cp "$tmp/scene/snapshot.png" "$tmp/scene/candidate.png"
    compare_scene_snapshot "$tmp/scene/candidate.png" >/dev/null || {
        fail "matching snapshot returned failure"
        bad=1
    }
    rm -rf "$tmp"
    pass $bad
}

test_compare_scene_snapshot_mismatch() {
    local bad tmp
    if ! scene_compare_tools_available; then
        pass
        return
    fi
    prepare_scene_compare_test
    tmp="$SCENE_TEST_TMP"
    convert -size 2x2 xc:white "$tmp/scene/candidate.png"
    if compare_scene_snapshot "$tmp/scene/candidate.png" >/dev/null; then
        fail "mismatching snapshot returned success"
        bad=1
    fi
    rm -rf "$tmp"
    pass $bad
}

test_compare_scene_snapshot_size_mismatch() {
    local bad tmp
    if ! scene_compare_tools_available; then
        pass
        return
    fi
    prepare_scene_compare_test
    tmp="$SCENE_TEST_TMP"
    convert -size 3x2 xc:black "$tmp/scene/candidate.png"
    if compare_scene_snapshot "$tmp/scene/candidate.png" >/dev/null; then
        fail "size mismatch returned success"
        bad=1
    fi
    rm -rf "$tmp"
    pass $bad
}

main $*
