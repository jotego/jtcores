#!/usr/bin/env bash
# Tests gen-compare-funcs on fixture folders (a few seconds).
# --integration also runs gen-compare.sh on two cores, HEAD against itself
# and against b9dc4a824, which must differ. It needs a jtcores checkout with
# setprj.sh sourced (a few minutes).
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
    test_worker
    test_worker_failure
    if [ "${1:-}" = --integration ]; then
        test_integration
        test_integration_differences
    fi
    echo PASS
}

setup() {
    script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
    # shellcheck source=gen-compare-funcs
    source "$script_dir/gen-compare-funcs"
    mkdir -p "/tmp/jtcores-$(id -u)"
    work=$(mktemp -d "/tmp/jtcores-$(id -u)/gen-compare-test.XXXXXX")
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
    local list=$work/expected norm=$work/expected-norm stem
    printf '%s\n' "gng/sidi/dbg/sim/sim-files 1" "moo/mister/nodbg/files-syn/files-syn 1" \
        "gng/mister/nodbg/files-syn/files-syn 1" "gng/mister/dbg/sim/sim-files 1" \
        "rastan/mister/dbg/sim/sim-files 1" > "$list"
    for stem in gng/mister/nodbg/files-syn/files-syn gng/mister/dbg/sim/sim-files; do
        put "$norm/$stem.stderr" "cannot parse files.yaml\n"
    done
    put "$norm/rastan/mister/dbg/sim/sim-files.stderr" \
        "@JTROOT@/cores/rastan/hdl/jtrastan_header.v did not match any file while parsing x\n"
    GC_NO_MRA=0 unexpected_failures "$list" "$list.out" "$norm"
    [ "$(cat "$list.out")" = $'gng/mister/nodbg/files-syn/files-syn 1\ngng/mister/dbg/sim/sim-files 1\nrastan/mister/dbg/sim/sim-files 1' ] ||
        fail "unexpected failures: $(cat "$list.out")"
    # --no-mra only accepts the failures caused by a missing header file
    GC_NO_MRA=1 unexpected_failures "$list" "$list.out" "$norm"
    [ "$(cat "$list.out")" = $'gng/mister/nodbg/files-syn/files-syn 1\ngng/mister/dbg/sim/sim-files 1' ] ||
        fail "--no-mra failures: $(cat "$list.out")"
}

test_usage() {
    local rc=0
    "$script_dir/gen-compare.sh" --targets nosuch a b > /dev/null 2>&1 || rc=$?
    [ $rc = 2 ] || fail "bad target must exit with 2"
    rc=0
    "$script_dir/gen-compare.sh" onlyone > /dev/null 2>&1 || rc=$?
    [ $rc = 2 ] || fail "one commit must exit with 2"
}

# worker_fixture <folder>: a side of a run with a fake jtframe and a tree
# with one core, c. The fake jtframe rewrites files that are already
# untracked, ignored or modified.
worker_fixture() {
    local w=$1 tree=$1/base/tree
    mkdir -p "$w/base/bin" "$tree/cores/c/cfg" "$tree/cores/c/hdl" "$tree/cores/c/ver"
    echo c > "$tree/cores/c/cfg/macros.def"
    echo c > "$tree/cores/c/cfg/mem.yaml"
    echo t > "$tree/cores/c/hdl/t.v"
    echo d > "$tree/cores/c/hdl/del.v"
    echo ver/ > "$tree/cores/c/.gitignore"
    git -C "$tree" init -q
    git -C "$tree" add .
    git -C "$tree" -c user.name=t -c user.email=t@t commit -qm fixture
    # left by an earlier phase, in an ignored folder
    echo original > "$tree/cores/c/ver/old.txt"
    cat > "$w/base/bin/jtframe" <<'EOF2'
#!/bin/bash
c=$JTROOT/cores/c
case "$1 $*" in
    mem*--local*) echo sim > "$c/ver/game/dump2bin.sh";;
    mem*) mkdir -p "$c/ver/game"; echo syn > "$c/ver/game/dump2bin.sh"; echo m1 >> "$c/hdl/t.v";;
    mmr*) echo "$1" >> "$c/ver/old.txt"; rm -f "$c/hdl/del.v";;
    files*sim*) rm -rf "$c/hdl";;
    files*syn*)
        echo m2 >> "$c/hdl/t.v"
        if [ -e "$JTROOT/../fail" ]; then echo x > "$c/hdl/secret.v"; chmod 000 "$c/hdl/secret.v"; fi;;
esac
echo ok
EOF2
    chmod +x "$w/base/bin/jtframe"
    (WORK=$w REPO=$tree BASE=x HEAD=x TARGETS=mister MODES=dbg NO_MD5=1 ROMS=/x EPOCH=1
        COMMIT_BASE="" COMMIT_HEAD="" EPOCH_BASE="" EPOCH_HEAD=""
        declare -p WORK REPO BASE HEAD TARGETS MODES NO_MD5 ROMS EPOCH \
            COMMIT_BASE COMMIT_HEAD EPOCH_BASE EPOCH_HEAD) > "$w/state.sh"
}

test_worker() {
    local w=$work/worker tree=$work/worker/base/tree out d rc=0
    worker_fixture "$w"
    GC_STATE=$w/state.sh "$script_dir/gen-compare.sh" --worker gen base c 2> "$w/stderr" || rc=$?
    [ $rc = 0 ] || fail "worker: status $rc $(cat "$w/stderr")"
    out=$w/base/out/c/mister/dbg
    [ "$(cat "$out/mem/tree/cores/c/ver/game/dump2bin.sh")" = syn ] || fail "worker: new file not captured"
    d=$out/sim/tree/cores/c/ver/game/dump2bin.sh
    [ -e "$d" ] && [ "$(cat "$d")" = sim ] || fail "worker: rewrite of an ignored file not captured"
    [ -e "$out/files-syn/tree/cores/c/hdl/t.v" ] || fail "worker: second change to a tracked file not captured"
    [ -e "$out/mmr/tree/cores/c/ver/old.txt" ] || fail "worker: rewrite of an existing ignored file not captured"
    [ "$(cat "$tree/cores/c/ver/old.txt")" = original ] || fail "worker: existing ignored file not restored"
    [ "$(cat "$tree/cores/c/hdl/t.v")" = t ] || fail "worker: tracked file not restored"
    [ "$(cat "$out/mmr/tree-deleted.txt" 2> /dev/null)" = cores/c/hdl/del.v ] ||
        fail "worker: deleted file not listed"
    [ "$(cat "$out/sim/tree-deleted.txt" 2> /dev/null)" = cores/c/hdl/t.v ] ||
        fail "worker: deleted folder not listed"
    [ "$(cat "$tree/cores/c/hdl/del.v")" = d ] || fail "worker: deleted file not restored"
    [ ! -e "$tree/cores/c/ver/game" ] || fail "worker: new files not removed"
    [ -e "$w/base/steps/c.gen.done" ] || fail "worker: no done mark"
    grep -qx c/mister/dbg/sim/sim-mem "$w/base/steps/c.gen" || fail "worker: step list"
    [ -e "$out/sim/sim-mem.rc" ] || fail "worker: no exit code"
}

# a failure of the worker itself, here copying an unreadable file, must
# give a non-zero status, never output that looks complete
test_worker_failure() {
    local w=$work/worker-fail rc=0
    worker_fixture "$w"
    touch "$w/base/fail"
    GC_STATE=$w/state.sh "$script_dir/gen-compare.sh" --worker gen base c 2> "$w/stderr" || rc=$?
    chmod -R u+rw "$w"
    [ $rc != 0 ] || fail "worker failure: status 0"
    [ ! -e "$w/base/steps/c.gen.done" ] || fail "worker failure: done mark written"
}

test_integration() {
    "$script_dir/gen-compare.sh" --work "$work/integration" --cores gng,1942 \
        --targets mister --no-md5 HEAD HEAD || fail "self-check found differences"
}

# positive control: b9dc4a824 predates the stable order of file lists and
# memory ports, so its output differs
test_integration_differences() {
    local rc=0 files=$work/integration-diff/report/files.txt repo
    repo=${JTROOT:-$(git -C "$script_dir" rev-parse --show-toplevel)}
    if ! git -C "$repo" cat-file -e 'b9dc4a824^{commit}' 2> /dev/null; then
        echo "SKIP positive control: commit b9dc4a824 is not in $repo" >&2
        return 0
    fi
    "$script_dir/gen-compare.sh" --work "$work/integration-diff" --cores gng,1942 \
        --targets mister --no-md5 b9dc4a824 HEAD > /dev/null || rc=$?
    [ $rc = 1 ] || fail "b9dc4a824 against HEAD must exit with 1, got $rc"
    gawk -F'\t' '$5=="files-syn" && $6=="files.qip" { n[$2]++ } END { exit !(n["gng"] && n["1942"]) }' \
        "$files" || fail "files.qip of gng and 1942 not listed: $(head "$files")"
}

main "$@"
