#!/usr/bin/env bash
set -euo pipefail

main() {
    setup
    test_released_seed
    test_all_failed
    test_failed_before_fit
    test_no_builds
    test_beta_core
    test_key_in_report
    echo PASS
}

setup() {
    script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    mkdir -p "$work/modules/jtframe/devops" "$work/release/mister"
    cp "$script_dir/save-reports.sh" "$work/modules/jtframe/devops/"
    save=$work/modules/jtframe/devops/save-reports.sh
}

add_build() {
    local dir=$work/cores/$1/seed/mister/$2/build/output_files file
    mkdir -p "$dir"
    for file in map.rpt map.summary fit.rpt fit.summary sta.rpt sta.summary flow.rpt asm.rpt; do
        echo "$1 seed $2" > "$dir/jt$1.$file"
    done
    echo "rbf $2" > "$dir/jt$1.rbf"
}

release() {
    cp "$work/cores/$1/seed/mister/$2/build/output_files/jt$1.rbf" "$work/release/mister/"
}

listing() {
    (cd "$work/log/reports/$1" && find . -type f | sort | xargs)
}

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

test_released_seed() {
    add_build aaa 0
    add_build aaa 77
    release aaa 77
    (cd / && "$save" aaa mister) > /dev/null
    [ "$(listing aaa)" = "./jtaaa.fit.rpt ./jtaaa.fit.summary ./jtaaa.map.rpt ./jtaaa.map.summary ./jtaaa.sta.rpt ./jtaaa.sta.summary" ] || fail "released seed: $(listing aaa)"
    grep -q "seed 77" "$work/log/reports/aaa/jtaaa.sta.rpt" || fail "reports of another seed"
}

test_all_failed() {
    add_build bbb 0
    add_build bbb 5
    "$save" bbb mister > /dev/null
    grep -q "seed 0" "$work/log/reports/bbb/failed-0/jtbbb.sta.rpt" || fail "first failed seed"
    grep -q "seed 5" "$work/log/reports/bbb/failed-5/jtbbb.sta.rpt" || fail "second failed seed"
}

test_failed_before_fit() {
    add_build ccc 0
    rm "$work"/cores/ccc/seed/mister/0/build/output_files/*.{fit,sta}.* "$work"/cores/ccc/seed/mister/0/build/output_files/*.rbf
    "$save" ccc mister > /dev/null
    [ "$(listing ccc)" = "./failed-0/jtccc.map.rpt ./failed-0/jtccc.map.summary" ] || fail "partial build: $(listing ccc)"
}

test_no_builds() {
    "$save" ddd mister > /dev/null || fail "core without builds"
    [ ! -e "$work/log/reports/ddd" ] || fail "folder for a core without builds"
}

test_beta_core() {
    add_build eee 0
    release eee 0
    echo "; VERILOG_MACRO ; JTFRAME_UNLOCKKEY=2882400001 ;" >> "$work/cores/eee/seed/mister/0/build/output_files/jteee.flow.rpt"
    "$save" eee mister > /dev/null || fail "beta core"
    if grep -rq 2882400001 "$work/log/reports"; then fail "beta key saved"; fi
}

test_key_in_report() {
    local text report=$work/cores/eee/seed/mister/0/build/output_files/jteee.map.rpt
    for text in JTFRAME_UNLOCKKEY 2882400001 ABCDEF01 10101011110011011110111100000001; do
        rm -rf "$work/log/reports/eee"
        { echo "; $text ;"; seq 200000; } > "$report"
        if "$save" eee mister > /dev/null 2>&1; then fail "accepted a report with $text"; fi
        [ ! -e "$work/log/reports/eee" ] || fail "saved a report with $text"
    done
}

main "$@"
