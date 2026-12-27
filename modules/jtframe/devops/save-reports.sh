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
    OUT=$ROOT/log/reports/$CORE
    shopt -s nullglob
    BUILDS=("$ROOT/cores/$CORE/seed/$TARGET"/*/build/output_files)
    if [ ${#BUILDS[@]} = 0 ]; then
        echo "save-reports.sh: no $TARGET builds of $CORE"
        return
    fi
    check_key
    rm -rf -- "$OUT"
    if ! save_released; then save_failed; fi
}

check_key() {
    local build key patterns
    for build in "${BUILDS[@]}"; do
        list_reports "$build"
        if [ ${#REPORTS[@]} = 0 ]; then continue; fi
        key=$(sed -n '/JTFRAME_UNLOCKKEY=/{s/.*JTFRAME_UNLOCKKEY=\([0-9]\+\).*/\1/p;q}' /dev/null "$build"/*.flow.rpt)
        patterns=(-e JTFRAME_UNLOCKKEY)
        if [ -n "$key" ]; then
            patterns+=(-e "$key" -e "$(printf %08x "$key")" -e "$(binary "$key")")
        fi
        if grep -qiF "${patterns[@]}" -- "${REPORTS[@]}"; then
            echo "save-reports.sh: the reports of $CORE show the beta key, not saved" >&2
            exit 1
        fi
    done
}

binary() {
    local k out=
    for ((k = 31; k >= 0; k--)); do out+=$((($1 >> k) & 1)); done
    echo "$out"
}

list_reports() {
    REPORTS=("$1"/*.{map,fit,sta}.{rpt,summary})
}

save_released() {
    local build rbf
    for build in "${BUILDS[@]}"; do
        for rbf in "$build"/*.rbf; do
            if cmp -s "$rbf" "$ROOT/release/$TARGET/$(basename "$rbf")"; then
                save "$build" "$OUT"
                return 0
            fi
        done
    done
    return 1
}

save_failed() {
    local build
    for build in "${BUILDS[@]}"; do
        save "$build" "$OUT/failed-$(basename "$(dirname "$(dirname "$build")")")"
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
