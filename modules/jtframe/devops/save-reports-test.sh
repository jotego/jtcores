#!/usr/bin/env bash
set -euo pipefail

main() {
    setup
    test_released_seed
    test_every_target
    test_all_failed
    test_failed_before_fit
    test_no_builds
    test_beta_core
    test_secret_in_report
    test_positive_key
    test_no_key_file
    echo PASS
}

setup() {
    script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    mkdir -p "$work/modules/jtframe/devops" "$work/jtutil"
    cp "$script_dir/save-reports.sh" "$work/modules/jtframe/devops/"
    save=$work/modules/jtframe/devops/save-reports.sh
    export JTUTIL=$work/jtutil
    printf '\x01\xef\xcd\xabother bytes of the beta key' > "$JTUTIL/beta.bin"
}

build_dir() {
    local dir=$work/cores/$1/seed/$2/$3/build
    if [ "$2" = mister ]; then dir=$dir/output_files; fi
    echo "$dir"
}

add_build() {
    local dir file
    dir=$(build_dir "$1" "$2" "$3")
    mkdir -p "$dir"
    for file in map.rpt map.summary fit.rpt fit.summary sta.rpt sta.summary flow.rpt asm.rpt; do
        echo "$1 seed $3" > "$dir/jt$1.$file"
    done
    echo "JTFRAME_UNLOCKKEY=2882400001" > "$dir/jt$1.qsf"
    echo "rbf $3" > "$dir/jt$1.rbf"
    if [ "$2" = pocket ]; then echo "reversed $3" > "$dir/jt$1.rbf_r"; fi
}

release() {
    local out=$work/release/$2 ext=rbf
    if [ "$2" = pocket ]; then
        out=$out/raw/Cores/jotego.jt$1
        ext=rbf_r
    fi
    mkdir -p "$out"
    cp "$(build_dir "$1" "$2" "$3")/jt$1.$ext" "$out/"
}

listing() {
    (cd "$work/log/reports/$2/$1" && find . -type f | sort | xargs)
}

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

test_released_seed() {
    add_build aaa mister 0
    add_build aaa mister 77
    release aaa mister 77
    (cd / && "$save" aaa mister) > /dev/null
    [ "$(listing aaa mister)" = "./jtaaa.fit.rpt ./jtaaa.fit.summary ./jtaaa.map.rpt ./jtaaa.map.summary ./jtaaa.sta.rpt ./jtaaa.sta.summary" ] || fail "released seed: $(listing aaa mister)"
    grep -q "seed 77" "$work/log/reports/mister/aaa/jtaaa.sta.rpt" || fail "reports of another seed"
}

test_every_target() {
    local target
    for target in mist sidi sidi128 pocket; do
        add_build aaa $target 0
        add_build aaa $target 9
        release aaa $target 9
        "$save" aaa $target > /dev/null
        grep -q "seed 9" "$work/log/reports/$target/aaa/jtaaa.sta.rpt" || fail "reports of $target"
    done
    [ -e "$work/log/reports/mister/aaa/jtaaa.sta.rpt" ] || fail "the reports of mister were lost"
}

test_all_failed() {
    add_build bbb sidi 0
    add_build bbb sidi 5
    mkdir -p "$work/log/sidi"
    echo paths > "$work/log/sidi/jtbbb-5.timing.rpt"
    echo paths > "$work/log/sidi/jtccc-5.timing.rpt"
    "$save" bbb sidi > /dev/null
    grep -q "seed 0" "$work/log/reports/sidi/bbb/failed-0/jtbbb.sta.rpt" || fail "first failed seed"
    grep -q "seed 5" "$work/log/reports/sidi/bbb/failed-5/jtbbb.sta.rpt" || fail "second failed seed"
    [ "$(find "$work/log/reports/sidi/bbb" -name '*.timing.rpt' -printf '%P')" = failed-5/jtbbb-5.timing.rpt ] || fail "timing paths"
}

test_failed_before_fit() {
    local dir
    add_build ccc mister 0
    dir=$(build_dir ccc mister 0)
    rm "$dir"/*.{fit,sta}.* "$dir"/*.rbf
    "$save" ccc mister > /dev/null
    [ "$(listing ccc mister)" = "./failed-0/jtccc.map.rpt ./failed-0/jtccc.map.summary" ] || fail "partial build: $(listing ccc mister)"
}

test_no_builds() {
    "$save" ddd mister > /dev/null || fail "core without builds"
    [ ! -e "$work/log/reports/mister/ddd" ] || fail "folder for a core without builds"
}

test_beta_core() {
    add_build eee pocket 0
    release eee pocket 0
    echo "; VERILOG_MACRO ; JTFRAME_UNLOCKKEY=2882400001 ;" >> "$(build_dir eee pocket 0)/jteee.flow.rpt"
    "$save" eee pocket > /dev/null || fail "beta core"
    [ -e "$work/log/reports/pocket/eee/jteee.map.rpt" ] || fail "reports of a beta core"
    if grep -rq 2882400001 "$work/log/reports"; then fail "beta key saved"; fi
}

refused() {
    if "$save" eee pocket > "$work/out" 2>&1; then fail "accepted $1"; fi
    [ ! -e "$work/log/reports/pocket/eee" ] || fail "saved $1"
    if grep -qiF -e "$1" "$work/out"; then fail "printed $1"; fi
}

test_secret_in_report() {
    local text file
    for file in map.rpt sta.summary; do
        for text in JTFRAME_UNLOCKKEY 2882400001 -1412567295 ABCDEF01 01efcdab 25363367401 \
            10101011110011011110111100000001 ghp_0123456789abcdefghijABCD \
            github_pat_0123456789abcdefghijABCD BETAKEY= "Authorization: Basic eHg6eXk="; do
            add_build eee pocket 0
            { echo "; $text ;"; seq 200000; } > "$(build_dir eee pocket 0)/jteee.$file"
            refused "$text"
        done
    done
    add_build eee pocket 0
    mkdir -p "$work/log/pocket"
    echo 2882400001 > "$work/log/pocket/jteee-0.timing.rpt"
    refused 2882400001
    rm "$work/log/pocket/jteee-0.timing.rpt"
}

test_positive_key() {
    "$save" eee pocket > /dev/null || fail "clean reports after the refused ones"
    printf '\xff\xff\xff\x7fother bytes' > "$JTUTIL/beta.bin"
    echo "; 2147483647 ;" > "$(build_dir eee pocket 0)/jteee.map.rpt"
    refused 2147483647
}

test_no_key_file() {
    add_build eee pocket 0
    rm "$JTUTIL/beta.bin"
    refused "a build without beta.bin"
    printf 'abc' > "$JTUTIL/beta.bin"
    refused "a build with a short beta.bin"
}

main "$@"
