#!/bin/bash
set -euo pipefail

main() {
    local core=${1:-}
    if [ $# -ne 1 ] || [[ $core == -* ]]; then
        usage
        exit 1
    fi
    local toml="$CORES/$core/cfg/mame2mra.toml"
    local header_file="$CORES/$core/hdl/jt${core}_header.v"
    if [ ! -e "$toml" ] || ! grep -q '^[[:space:]]*registers[[:space:]]*=' "$toml"; then
        rm -f "$header_file"
        return 0
    fi
    if [ "$header_file" -nt "$toml" ] && [ "$header_file" -nt "$JTFRAME/hdl/inc/header.v" ] &&
       [ ! "$CORES/$core/cfg/mem.yaml" -nt "$header_file" ]; then
        return 0
    fi
    jtframe mra "$core" --skipMRA --skipROM --skipPocket > /dev/null
}

usage() {
    cat >&2 <<EOF
Usage: gen-header.sh <core>

Generates hdl/jt<core>_header.v from the header registers in mame2mra.toml when
the file is missing or older than the TOML file, mem.yaml or the JTFRAME
template, and removes it when the core has no registers.
EOF
}

main "$@"
