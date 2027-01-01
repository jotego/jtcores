#!/usr/bin/env bash
set -euo pipefail

main() {
    if [ $# != 2 ]; then
        echo "Usage: save-reports.sh <core> <target>" >&2
        exit 2
    fi
    ROOT=$(cd -- "$(dirname -- "$(realpath -- "$0")")/../../.." && pwd)
    CORE=$1
    TARGET=$2
    OUT=$ROOT/log/reports/$TARGET/$CORE
    shopt -s nullglob
    rm -rf -- "$OUT"
    BUILDS=("$ROOT/cores/$CORE/seed/$TARGET"/*/build)
    if [ ${#BUILDS[@]} = 0 ]; then
        echo "save-reports.sh: no $TARGET builds of $CORE"
        return
    fi
    read_key
    check_secrets
    if ! save_released; then save_failed; fi
}

read_key() {
    local file=${JTUTIL:-}/beta.bin bytes number
    if [ ! -s "$file" ]; then
        echo "save-reports.sh: no beta.bin in JTUTIL to compare with, reports not saved" >&2
        exit 1
    fi
    bytes=$(od -An -v -tx1 -N4 "$file" | tr -d ' \n')
    if [ ${#bytes} != 8 ]; then
        echo "save-reports.sh: beta.bin is too short, reports not saved" >&2
        exit 1
    fi
    number=$((16#${bytes:6:2}${bytes:4:2}${bytes:2:2}${bytes:0:2}))
    KEY_FORMS=(-e JTFRAME_UNLOCKKEY -e "$bytes" -e "$number" -e "$(printf %08x "$number")"
        -e "$(printf %o "$number")" -e "$(binary "$number")")
    if [ "$number" -ge $((1 << 31)) ]; then
        KEY_FORMS+=(-e "-$(((1 << 32) - number))")
    fi
}

binary() {
    local k out=
    for ((k = 31; k >= 0; k--)); do out+=$((($1 >> k) & 1)); done
    echo "$out"
}

check_secrets() {
    local build token='gh[opsur]_[A-Za-z0-9]{20}|github_pat_[A-Za-z0-9_]{20}|BETAKEY|authorization: *(basic|bearer)|BEGIN [A-Z ]*PRIVATE KEY'
    for build in "${BUILDS[@]}"; do
        list_reports "$build"
        if [ ${#REPORTS[@]} = 0 ]; then continue; fi
        refuse_match -iF "${KEY_FORMS[@]}"
        refuse_match -iE -e "$token"
    done
}

refuse_match() {
    local status=0
    grep -q "$@" -- "${REPORTS[@]}" || status=$?
    if [ $status != 1 ]; then
        echo "save-reports.sh: the $TARGET reports of $CORE may show a secret, not saved" >&2
        exit 1
    fi
}

list_reports() {
    local map seed timing
    seed=$(basename "$(dirname "$1")")
    REPORTS=("$1"/{,output_files/}*.{map,fit,sta}.{rpt,summary})
    for map in "$1"/{,output_files/}*.map.rpt; do
        timing=$ROOT/log/$TARGET/$(basename "$map" .map.rpt)-$seed.timing.rpt
        if [ -e "$timing" ]; then REPORTS+=("$timing"); fi
    done
}

save_released() {
    local build rbf file published
    published=("$ROOT/release/$TARGET"/*.rbf "$ROOT/release/$TARGET"/raw/Cores/*/*.rbf_r)
    for build in "${BUILDS[@]}"; do
        for rbf in "$build"/{,output_files/}*.{rbf,rbf_r}; do
            for file in "${published[@]}"; do
                if [ "$(basename "$rbf")" = "$(basename "$file")" ] && cmp -s "$rbf" "$file"; then
                    save "$build" "$OUT"
                    return 0
                fi
            done
        done
    done
    return 1
}

save_failed() {
    local build
    for build in "${BUILDS[@]}"; do
        save "$build" "$OUT/failed-$(basename "$(dirname "$build")")"
    done
}

save() {
    list_reports "$1"
    if [ ${#REPORTS[@]} = 0 ]; then return; fi
    mkdir -p "$2"
    cp -- "${REPORTS[@]}" "$2"
    echo "save-reports.sh: ${#REPORTS[@]} files saved to ${2#"$ROOT"/}"
}

main "$@"
