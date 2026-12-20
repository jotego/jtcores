#!/usr/bin/env bash
# Run the SymbiYosys suites registered by .formalunit markers.
set -euo pipefail

main() {
    local root jobs=${JTCI_JOBS:-4} list=0 only='' path='' output='' pinned=0
    local -a suites=() tasks=()
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd -P)
    while (($#)); do
        case "$1" in
            --list) list=1 ;;
            --only) only=${2:?missing filter}; shift ;;
            --run) path=${2:?missing suite directory or .sby file}; shift ;;
            --jobs|-j) jobs=${2:?missing job count}; shift ;;
            --output) output=${2:?missing output directory}; shift ;;
            --install) pinned=1 ;;
            --) shift; tasks=("$@"); break ;;
            -h|--help) usage; return ;;
            *) usage >&2; return 2 ;;
        esac
        shift
    done
    [[ $jobs =~ ^[1-9][0-9]*$ ]] || { echo 'Invalid job count' >&2; return 2; }
    discover_suites
    if (( ! ${#suites[@]} )); then echo 'No matching formal suites' >&2; return 1; fi
    if (( list )); then printf '%s\n' "${suites[@]}"; return; fi
    if (( ${#tasks[@]} && ${#suites[@]} != 1 )); then
        echo 'Select exactly one suite when specifying tasks' >&2
        return 2
    fi
    local bindir installer="$root/modules/jtframe/devops/formal-tools.sh"
    if (( pinned )); then
        bindir=$("$installer")
        export PATH="$bindir:$PATH"
    elif ! command -v sby >/dev/null && bindir=$("$installer" --cached); then
        export PATH="$bindir:$PATH"
    fi
    command -v sby >/dev/null || { echo 'SymbiYosys missing. Try --install.' >&2; return 1; }
    if [[ -z $output ]]; then output=$(mktemp -d "${TMPDIR:-/tmp}/jtformal.XXXXXXXX"); fi
    mkdir -p "$output"
    output=$(realpath "$output")
    echo "Formal results: $output"
    run_suites
}

usage() {
    echo 'Usage: formalunit.sh [--list] [--only substring] [--run directory|file.sby]'
    echo '                 [--install] [--jobs N] [--output directory] [-- task ...]'
    echo 'Default: run all marked suites. --install caches the pinned Linux x64/ARM64 tools.'
}

discover_suites() {
    local file marker
    local -a candidates=()
    shopt -s nullglob
    if [[ -n $path ]]; then
        if [[ -d $path ]]; then candidates=("$path"/*.sby)
        elif [[ -f $path && $path == *.sby ]]; then candidates=("$path")
        else echo "Invalid suite: $path" >&2; return 2; fi
    else
        while IFS= read -r -d '' marker; do
            candidates+=("${marker%/*}"/*.sby)
        done < <(find "$root/modules" "$root/cores" -name .formalunit -type f -print0 | sort -z)
    fi
    for file in "${candidates[@]}"; do
        file=$(realpath "$file")
        file=${file#"$root/"}
        if [[ $file == *"$only"* ]]; then suites+=("$file"); fi
    done
}

run_suites() {
    local file dir log failed=0 count=0
    for file in "${suites[@]}"; do
        dir="$output/$count-$(basename "$file" .sby)"
        mkdir -p "$dir"
        log="$dir/sby.log"
        echo "Running $file"
        if (cd "$root" && cd "$(dirname "$file")" &&
            sby -f -j "$jobs" --prefix "$dir/run" "$(basename "$file")" "${tasks[@]}") >"$log" 2>&1; then
            echo "PASS $file"
        else
            echo "FAIL $file ($log)" >&2
            tail -40 "$log" >&2
            failed=$((failed+1))
        fi
        count=$((count+1))
    done
    echo "$count suites, $failed failed"
    ((failed == 0))
}

main "$@"
