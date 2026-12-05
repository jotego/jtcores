#!/usr/bin/env bash
# Tests gen-compare-funcs on fixture folders (a few seconds).
# --integration also runs gen-compare.sh HEAD HEAD on two cores, which
# needs a jtcores checkout with setprj.sh sourced (about one minute).
set -euo pipefail

main() {
    setup
    test_normalize
    test_legacy
    test_failed_on_both
    test_compare
    test_report
    test_rom_md5
    test_errors
    test_expected_failures
    test_usage
    if [ "${1:-}" = --integration ]; then test_integration; fi
    echo PASS
}

setup() {
    script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
    # shellcheck source=gen-compare-funcs
    source "$script_dir/gen-compare-funcs"
    work=$(mktemp -d)
    trap 'rm -rf -- "$work"' EXIT
    GC_JOBS=2
}

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# put <file> <text>
put() {
    mkdir -p "$(dirname "$1")"
    printf '%b' "$2" > "$1"
}

test_normalize() {
    local side=$work/side raw=$work/side/out norm=$work/norm
    local d=$raw/gng/mister/dbg
    put "$d/files-syn/files.qip" "set VERILOG_FILE $side/tree/cores/gng/hdl/a.v\nlog $side/x\n"
    put "$d/files-syn/files-syn.stderr" "2026/12/05 18:00:01 warning b\n2026/12/05 18:00:01 warning a\n"
    put "$d/cfgstr-bash/cfgstr-bash.stdout" "export B=1\nexport A=1\n"
    put "$d/cfgstr-cfgstr/cfgstr-cfgstr.stdout" "B\nA\n"
    put "$d/sim/sim-cfgstr.stdout" "+define+B\n+define+A\n"
    put "$raw/gng/mra/nodbg/mra/mra0123456789ABCDEF.bin" "x"
    put "$raw/gng/mra/nodbg/mra/mra.stdout" "as31 wrote mra0123456789ABCDEF.bin\n"
    ln -s "$side/tree/cores/gng/hdl/a.v" "$d/files-syn/link.v"
    GC_LEGACY=0 normalize_tree "$raw" "$norm" "$side/tree" "$side"
    d=$norm/gng/mister/dbg
    [ "$(cat "$d/files-syn/files.qip")" = $'set VERILOG_FILE @JTROOT@/cores/gng/hdl/a.v\nlog @WORK@/x' ] ||
        fail "path masks"
    [ "$(readlink "$d/files-syn/link.v")" = @JTROOT@/cores/gng/hdl/a.v ] || fail "symbolic link mask"
    [ "$(cat "$d/files-syn/files-syn.stderr")" = $'warning a\nwarning b' ] || fail "stderr mask and order"
    [ "$(cat "$d/cfgstr-bash/cfgstr-bash.stdout")" = $'export A=1\nexport B=1' ] || fail "cfgstr bash order"
    [ "$(cat "$d/sim/sim-cfgstr.stdout")" = $'+define+A\n+define+B' ] || fail "sim cfgstr order"
    [ "$(cat "$d/cfgstr-cfgstr/cfgstr-cfgstr.stdout")" = $'B\nA' ] || fail "the config string must keep its order"
    [ ! -e "$norm/gng/mra/nodbg/mra/mra0123456789ABCDEF.bin" ] || fail "as31 temp file kept"
    grep -q 'wrote mra@TMP@.bin' "$norm/gng/mra/nodbg/mra/mra.stdout" || fail "as31 temp name"
    [ -e "$raw/gng/mra/nodbg/mra/mra0123456789ABCDEF.bin" ] || fail "raw output modified"
    grep -q "$side/tree" "$raw/gng/mister/dbg/files-syn/files.qip" || fail "raw output modified"
}

test_legacy() {
    local raw=$work/legacy/out norm=$work/legacy-norm d
    d=$raw/gng/mister/dbg
    put "$d/cfgstr-bash/cfgstr-bash.stdout" 'export JTFRAME_TIMESTAMP="1796493586"\nexport DATE="261205"\nexport JTFRAME_COMMIT="b9dc4a8"\nexport JTFRAME_COMMIT_DEC="194888872"\n'
    put "$raw/gng/mra/nodbg/mra/jtbin/mra/a.mra" '(c) Jose Tejada, 2026. Please\n"date_release": "2026-12-05"\n"year": 2026,\n'
    GC_LEGACY=1 GC_COMMITS="b9dc4a8 194888872" normalize_tree "$raw" "$norm" /nonexistent/tree /nonexistent
    d=$norm/gng/mister/dbg/cfgstr-bash/cfgstr-bash.stdout
    grep -q 'JTFRAME_TIMESTAMP="@TIMESTAMP@"' "$d" || fail "legacy timestamp"
    grep -q 'DATE="@DATE@"' "$d" || fail "legacy date"
    grep -q 'JTFRAME_COMMIT="@COMMIT@"' "$d" || fail "legacy commit"
    grep -q 'JTFRAME_COMMIT_DEC="@COMMIT@"' "$d" || fail "legacy decimal commit"
    d=$norm/gng/mra/nodbg/mra/jtbin/mra/a.mra
    [ "$(cat "$d")" = $'(c) Jose Tejada, @YEAR@. Please\n"date_release": "@DATE@"\n"year": @YEAR@,' ] ||
        fail "legacy MRA and Pocket masks"
}

test_failed_on_both() {
    local a=$work/fob/base b=$work/fob/head side
    for side in "$a" "$b"; do
        put "$side/c/mister/dbg/files-syn/files-syn.rc" "1\n"
        put "$side/c/mister/dbg/files-syn/files-syn.stderr" "missing x\n"
        put "$side/c/mister/dbg/mmr/mmr.rc" "1\n"
        put "$side/c/mister/dbg/mmr/tree/cores/c/hdl/x.v" "partial"
    done
    put "$a/c/mister/dbg/files-syn/files.qip" "a\nb\n"
    put "$b/c/mister/dbg/files-syn/files.qip" "b\n"
    put "$a/c/mister/dbg/mmr/mmr.stderr" "one\n"
    put "$b/c/mister/dbg/mmr/mmr.stderr" "two\n"
    for side in "$a" "$b"; do
        put "$side/c/mister/dbg/sim/sim-files.rc" "1\n"
        put "$side/c/mister/dbg/sim/sim-files.stderr" "no sim.yaml\n"
        put "$side/c/mister/dbg/sim/sim-files.files" "game.f\n"
        put "$side/c/mister/dbg/sim/game.f" "partial\n"
        put "$side/c/mister/dbg/sim/mem_ports.inc" "kept\n"
    done
    failed_on_both "$a" "$b" "$work/fob/list"
    [ ! -e "$a/c/mister/dbg/sim/game.f" ] || fail "shared folder: partial output kept"
    [ -e "$b/c/mister/dbg/sim/mem_ports.inc" ] || fail "shared folder: output of another step dropped"
    [ "$(cat "$work/fob/list")" = $'c/mister/dbg/files-syn/files-syn 1\nc/mister/dbg/sim/sim-files 1' ] ||
        fail "failed on both list: $(cat "$work/fob/list")"
    [ ! -e "$a/c/mister/dbg/files-syn/files.qip" ] || fail "partial output kept"
    [ -e "$b/c/mister/dbg/files-syn/files-syn.stderr" ] || fail "stderr dropped"
    [ -e "$b/c/mister/dbg/mmr/tree/cores/c/hdl/x.v" ] || fail "a step with different stderr was dropped"
}

test_compare() {
    local a=$work/cmp/base b=$work/cmp/head
    put "$a/gng/mister/dbg/mem/same.v" "x"
    put "$b/gng/mister/dbg/mem/same.v" "x"
    put "$a/gng/mister/nodbg/mem/tree/cores/gng/mister/jtgng_game_sdram.v" "a"
    put "$b/gng/mister/nodbg/mem/tree/cores/gng/mister/jtgng_game_sdram.v" "b"
    put "$a/gng/mra/nodbg/mra/jtbin/mra/Ghosts'n Goblins (World).mra" "old"
    put "$b/gng/mra/nodbg/mra/jtbin/mra/Ghosts'n Goblins (World).mra" "new"
    put "$a/kiwi/pocket/dbg/msg/msg.hex" "1"
    put "$b/kiwi/pocket/dbg/msg/new.hex" "1"
    ln -s target1 "$a/gng/mister/dbg/mem/link"
    ln -s target2 "$b/gng/mister/dbg/mem/link"
    compare_trees "$a" "$b" "$work/cmp/files.txt"
    local expected
    expected=$(printf '%s\t' changed gng mister dbg mem link; echo
        printf '%s\t' changed gng mister nodbg mem tree/cores/gng/mister/jtgng_game_sdram.v; echo
        printf '%s\t' changed gng mra nodbg mra "jtbin/mra/Ghosts'n Goblins (World).mra"; echo
        printf '%s\t' removed kiwi pocket dbg msg msg.hex; echo
        printf '%s\t' added kiwi pocket dbg msg new.hex; echo)
    [ "$(sed 's/$/\t/' "$work/cmp/files.txt" | LC_ALL=C sort)" = "$(LC_ALL=C sort <<< "$expected")" ] ||
        fail "compare_trees: $(cat "$work/cmp/files.txt")"
    write_diffs "$a" "$b" "$work/cmp/files.txt" "$work/cmp/diffs"
    grep -q '^+new' "$work/cmp/diffs/gng/mra-nodbg.diff" || fail "MRA diff"
    grep -q '^-1' "$work/cmp/diffs/kiwi/pocket-dbg.diff" || fail "removed file diff"
    compare_status "$work/cmp/files.txt" && fail "differences must give status 1"
    : > "$work/cmp/empty.txt"
    compare_status "$work/cmp/empty.txt" || fail "no differences must give status 0"
}

test_report() {
    local table
    table=$(summary_table "$work/cmp/files.txt" "mra mister pocket" "1942 gng kiwi")
    grep -qF '| gng | 0/1 | 1/1 | = |' <<< "$table" || fail "gng row: $table"
    grep -qF '| kiwi | = | = | 2/0 |' <<< "$table" || fail "kiwi row: $table"
    grep -qF '1 cores identical.' <<< "$table" || fail "identical count: $table"
    printf '%s\t' changed gng mister nodbg parse-qsf gng.qsf | sed 's/\t$/\n/' >> "$work/cmp/files.txt"
    table=$(output_table "$work/cmp/files.txt")
    grep -qF '| changed | parse-qsf | <core>.qsf | 1 | 1 |' <<< "$table" || fail "core file name: $table"
    grep -qF '| changed | mem | cores/<core>/mister/jt<core>_game_sdram.v | 1 | 1 |' <<< "$table" ||
        fail "output table: $table"
}

test_rom_md5() {
    local a=$work/md5/base b=$work/md5/head
    put "$a/c/mra/nodbg/mra/jtbin/mra/A b.mra" '<rom asm_md5="aaaa">\n'
    put "$b/c/mra/nodbg/mra/jtbin/mra/A b.mra" '<rom asm_md5="bbbb">\n'
    put "$a/c/mra/nodbg/mra/jtbin/mra/same.mra" '<rom asm_md5="cccc">\n'
    put "$b/c/mra/nodbg/mra/jtbin/mra/same.mra" '<rom asm_md5="cccc">\n'
    put "$a/c/mra/dbg/mra/jtbin/mra/dbg.mra" '<rom asm_md5="dddd">\n'
    put "$a/c/mra/nodbg/mra/jtbin/mra/nomd5.mra" '<rom>\n'
    put "$b/c/mra/nodbg/mra/jtbin/mra/nomd5.mra" '<rom>\n'
    put "$b/c/mra/nodbg/mra/jtbin/mra/two.mra" '<rom asm_md5="11"><rom asm_md5="22">\n'
    rom_md5 "$a" "$b" "$work/md5/out"
    [ "$(cat "$work/md5/out")" = $'c/mra/nodbg/mra/jtbin/mra/A b.mra\taaaa\tbbbb\nc/mra/nodbg/mra/jtbin/mra/two.mra\tmissing\t11,22' ] ||
        fail "rom md5: $(cat "$work/md5/out")"
}

# a failure inside a phase must be returned, never read as "no differences"
test_errors() {
    local missing=$work/does-not-exist
    if normalize_tree "$missing" "$work/err/norm" /x /x 2> /dev/null; then fail "normalize_tree ignored an error"; fi
    if compare_trees "$work/cmp/base" "$missing" "$work/err/files.txt" 2> /dev/null; then
        fail "compare_trees ignored a missing folder"
    fi
    if failed_on_both "$missing" "$work/cmp/head" "$work/err/fob" 2> /dev/null; then
        fail "failed_on_both ignored a missing folder"
    fi
    if write_diffs "$work/cmp/base" "$work/cmp/head" "$work/cmp/files.txt" /proc/no/such 2> /dev/null; then
        fail "write_diffs ignored an error"
    fi
}

test_expected_failures() {
    local list=$work/expected
    printf '%s\n' "gng/sidi/dbg/sim/sim-files 1" "moo/mister/nodbg/files-syn/files-syn 1" \
        "gng/mister/nodbg/files-syn/files-syn 1" "gng/mister/dbg/sim/sim-files 1" > "$list"
    GC_NO_MRA=0 unexpected_failures "$list" "$list.out"
    [ "$(cat "$list.out")" = $'gng/mister/nodbg/files-syn/files-syn 1\ngng/mister/dbg/sim/sim-files 1' ] ||
        fail "unexpected failures: $(cat "$list.out")"
    GC_NO_MRA=1 unexpected_failures "$list" "$list.out"
    [ ! -s "$list.out" ] || fail "--no-mra failures: $(cat "$list.out")"
}

test_usage() {
    local rc=0
    "$script_dir/gen-compare.sh" --targets nosuch a b > /dev/null 2>&1 || rc=$?
    [ $rc = 2 ] || fail "bad target must exit with 2"
    rc=0
    "$script_dir/gen-compare.sh" onlyone > /dev/null 2>&1 || rc=$?
    [ $rc = 2 ] || fail "one commit must exit with 2"
}

test_integration() {
    "$script_dir/gen-compare.sh" --work "$work/integration" --cores gng,1942 \
        --targets mister --no-md5 HEAD HEAD || fail "self-check found differences"
}

main "$@"
