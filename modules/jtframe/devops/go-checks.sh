#!/bin/bash
# Static checks for the jtframe and jtutil Go modules
# Usage: go-checks.sh [--deadcode]
# Fails when a file is not gofmt-clean, or when go vet or staticcheck report
# anything. staticcheck and deadcode are the versions pinned by the tool
# directives in each go.mod, and staticcheck.conf selects the checks.
# --deadcode also lists unreachable functions, without failing.

main() {
    set -uo pipefail
    local src status=0 deadcode=0
    if [ "${1:-}" = --deadcode ]; then deadcode=1; fi
    src="$(cd "$(dirname "${BASH_SOURCE[0]}")/../src" && pwd -P)"
    for module in jtframe jtutil; do
        cd "$src/$module" || return 1
        check_gofmt "$module" || status=1
        run_check "$module" "go vet" go vet ./... || status=1
        run_check "$module" staticcheck go tool staticcheck ./... || status=1
        if [ $deadcode = 1 ]; then
            echo "$module: deadcode (not enforced)"
            go tool deadcode -test . || true
        fi
    done
    return $status
}

# gofmt from the toolchain that go.mod selects, not the one in PATH
check_gofmt() {
    local unformatted
    unformatted="$("$(go env GOROOT)/bin/gofmt" -l .)" || return 1
    if [ -n "$unformatted" ]; then
        echo "$1: run go fmt ./... on these files:"
        echo "$unformatted"
        return 1
    fi
    echo "$1: gofmt clean"
}

run_check() {
    local module="$1" name="$2"
    shift 2
    if ! "$@"; then
        echo "$module: $name failed"
        return 1
    fi
    echo "$module: $name clean"
}

main "$@"
