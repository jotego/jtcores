#!/bin/bash
# Copies each cores/<core>/ver/<setname>/reg.cab to <dir>/<setname>.cab
# Usage: reg-cabs.sh [-o <dir>] [--check] [core...]
# The default <dir> is release/cab in the repository that holds this script.
# --check copies nothing and fails when a CAB is not for a main set.

main() {
    set -euo pipefail
    find_root
    parse_args "$@"
    list_cabs
    check_duplicates
    if [ $CHECK = 1 ]; then
        check_main
        return
    fi
    check_stale
    copy_cabs
}

find_root() {
    ROOT=$(cd -- "$(dirname -- "$(realpath -- "$0")")/../../.." && pwd)
    OUT=$ROOT/release/cab
    CORES=()
    CHECK=0
}

parse_args() {
    while [ $# -gt 0 ]; do
        case "$1" in
            -o)
                [ $# -gt 1 ] || fail "-o needs a folder"
                OUT=$2
                shift;;
            --check)
                CHECK=1;;
            -h|--help)
                sed -n '2,5s/^# //p' "$0"
                exit 0;;
            -*)
                fail "unknown option $1";;
            *)
                [ -d "$ROOT/cores/$1" ] || fail "unknown core $1"
                CORES+=("$1");;
        esac
        shift
    done
}

list_cabs() {
    local core
    shopt -s nullglob
    CABS=()
    if [ ${#CORES[@]} = 0 ]; then
        CABS=("$ROOT"/cores/*/ver/*/reg.cab)
    else
        for core in "${CORES[@]}"; do
            CABS+=("$ROOT/cores/$core/ver/"*/reg.cab)
        done
    fi
}

setname() {
    basename "$(dirname "$1")"
}

check_duplicates() {
    local dup
    [ ${#CABS[@]} = 0 ] && return
    dup=$(for cab in "${CABS[@]}"; do setname "$cab"; done | sort | uniq -d)
    [ -z "$dup" ] || fail "duplicated setname: $(echo "$dup" | xargs)"
}

# A leftover .cab would add a game to the regression list, but -o may point at
# hand-written files, so stop rather than delete them
check_stale() {
    local cab name stale=()
    declare -A written=()
    for cab in "${CABS[@]}"; do written[$(setname "$cab").cab]=1; done
    for cab in "$OUT"/*.cab; do
        name=$(basename "$cab")
        [ -n "${written[$name]:-}" ] || stale+=("$name")
    done
    [ ${#stale[@]} = 0 ] || fail "$OUT holds .cab files without a reg.cab: ${stale[*]}. Use an empty folder"
}

# The regression only gets the MRA files at the top of release/mra. jtframe mra
# writes there the sets without cloneof in doc/mame.xml and those listed in
# main_setnames of mame2mra.toml. The rest go to _alternatives
check_main() {
    [ ${#CABS[@]} = 0 ] && return
    python3 - "$ROOT" "${CABS[@]}" <<'PY'
import os, re, sys, tomllib
root, cabs = sys.argv[1], sys.argv[2:]
clone = {}
with open(os.path.join(root, "doc", "mame.xml")) as f:
    for line in f:
        m = re.search(r'<machine name="([^"]+)"([^>]*)>', line)
        if m:
            c = re.search(r'cloneof="([^"]+)"', m.group(2))
            clone[m.group(1)] = c.group(1) if c else ""
def lower_keys(d):
    return {k.lower(): lower_keys(v) if isinstance(v, dict) else v for k, v in d.items()}
bad = []
for cab in cabs:
    setname = os.path.basename(os.path.dirname(cab))
    core = os.path.basename(os.path.dirname(os.path.dirname(os.path.dirname(cab))))
    toml = os.path.join(root, "cores", core, "cfg", "mame2mra.toml")
    if not os.path.exists(toml):
        continue
    with open(toml, "rb") as f:
        main_sets = lower_keys(tomllib.load(f)).get("parse", {}).get("main_setnames", [])
    if setname not in clone:
        bad.append("%s/%s: not in doc/mame.xml" % (core, setname))
    elif clone[setname] and setname not in main_sets:
        bad.append("%s/%s: clone of %s, its MRA goes to _alternatives" % (core, setname, clone[setname]))
for b in bad:
    print("reg-cabs.sh:", b, file=sys.stderr)
if bad:
    print("reg-cabs.sh: only main sets can have a reg.cab", file=sys.stderr)
    sys.exit(1)
print("%d CAB files are for main sets" % len(cabs))
PY
}

copy_cabs() {
    local cab
    mkdir -p "$OUT"
    for cab in "${CABS[@]}"; do
        cp "$cab" "$OUT/$(setname "$cab").cab"
    done
    echo "${#CABS[@]} CAB files copied to $OUT"
}

fail() {
    echo "reg-cabs.sh: $*" >&2
    exit 1
}

main "$@"
