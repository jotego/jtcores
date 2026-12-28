#!/usr/bin/env bash
# Compares the files that the jtframe Go generators produce at two commits.
# See modules/jtframe/doc/gen-compare.md
set -uo pipefail

main() {
    if [ "${1:-}" = --worker ]; then
        shift
        worker "$@"
        return
    fi
    T0=$(date +%s)
    parse_args "$@"
    resolve_commits
    prepare_work
    trap cleanup EXIT
    trap 'exit 2' INT TERM
    timed trees prepare_trees
    timed build build_all
    choose_overrides
    list_cores
    save_state
    timed mra run_mra_phase
    timed generators run_gen_phase
    check_leaks base
    check_leaks head
    check_steps base
    check_steps head
    timed compare compare_sides
    measure_disk
    write_report
    finish
}

usage() {
    cat <<EOF
Usage: gen-compare.sh [options] <base> <head>
       gen-compare.sh [options] --merge-base <branch> [<head>]

Runs the jtframe generators at two commits and compares their output.
Exit status: 0 identical, 1 differences, 2 usage or tool error.

  --cores a,b,...    cores to run (default: every core with cfg/macros.def)
  --targets t,...    default: $GC_TARGETS_ALL
  --modes dbg,nodbg  default: both
  --no-mra           skip jtframe mra
  --no-md5           MRA files without asm_md5; no ROM zip is read
  --roms DIR         MAME zips (default \$HOME/.mame/roms)
  --jobs N           parallel generator jobs (default nproc/2, at most 8)
  --mra-jobs N       parallel jtframe mra jobs (default 4)
  --work DIR         work folder (default /tmp/jtcores-\$(id -u)/gen-compare/<base>-<head>)
  --keep-trees       keep the two worktrees
  --summary FILE     also write the Markdown summary to FILE
  --no-overrides     leave SOURCE_DATE_EPOCH and JTFRAME_SOURCE_COMMIT unset
                     and mask time and commit values instead
EOF
}

parse_args() {
    CORES_ARG="" TARGETS=${GC_TARGETS_ALL// /,} MODES=dbg,nodbg
    NO_MRA=0 NO_MD5=0 ROMS=$HOME/.mame/roms
    JOBS=$(( $(nproc) / 2 )); [ "$JOBS" -gt 8 ] && JOBS=8; [ "$JOBS" -lt 1 ] && JOBS=1
    MRA_JOBS=4 WORK="" KEEP=0 SUMMARY="" NO_OVERRIDES=0 MERGE_BASE=""
    local positional=()
    while [ $# -gt 0 ]; do
        case "$1" in
            --cores) CORES_ARG=${2-}; shift;;
            --targets) TARGETS=${2-}; shift;;
            --modes) MODES=${2-}; shift;;
            --no-mra) NO_MRA=1;;
            --no-md5) NO_MD5=1;;
            --roms) ROMS=${2-}; shift;;
            --jobs) JOBS=${2-}; shift;;
            --mra-jobs) MRA_JOBS=${2-}; shift;;
            --work) WORK=${2-}; shift;;
            --keep-trees) KEEP=1;;
            --summary) SUMMARY=${2-}; shift;;
            --no-overrides) NO_OVERRIDES=1;;
            --merge-base) MERGE_BASE=${2-}; shift;;
            -h|--help) usage; exit 0;;
            -*) usage_error "unknown option $1";;
            *) positional+=("$1");;
        esac
        shift || usage_error "missing value"
    done
    if [ -n "$MERGE_BASE" ]; then
        [ ${#positional[@]} -le 1 ] || usage_error "--merge-base takes at most one commit"
        HEAD_REF=${positional[0]:-HEAD}
    else
        [ ${#positional[@]} = 2 ] || usage_error "expected two commits"
        BASE_REF=${positional[0]} HEAD_REF=${positional[1]}
    fi
    TARGETS=${TARGETS//,/ } MODES=${MODES//,/ }
    local each
    for each in $TARGETS; do
        [[ " $GC_TARGETS_ALL " = *" $each "* ]] || usage_error "unknown target $each"
    done
    for each in $MODES; do
        [[ "$each" = dbg || "$each" = nodbg ]] || usage_error "unknown mode $each"
    done
    [[ "$JOBS" =~ ^[1-9][0-9]*$ && "$MRA_JOBS" =~ ^[1-9][0-9]*$ ]] || usage_error "bad job count"
}

usage_error() {
    echo "gen-compare.sh: $*" >&2
    usage >&2
    exit 2
}

fatal() {
    echo "gen-compare.sh: $*" >&2
    exit 2
}

resolve_commits() {
    REPO=${JTROOT:-$(git rev-parse --show-toplevel)}
    [ -n "$MERGE_BASE" ] && BASE_REF=$(git -C "$REPO" merge-base "$MERGE_BASE" "$HEAD_REF")
    BASE=$(git -C "$REPO" rev-parse --verify -q "$BASE_REF^{commit}") || fatal "unknown commit $BASE_REF"
    HEAD=$(git -C "$REPO" rev-parse --verify -q "$HEAD_REF^{commit}") || fatal "unknown commit $HEAD_REF"
}

prepare_work() {
    [ -n "$WORK" ] || WORK=/tmp/jtcores-$(id -u)/gen-compare/${BASE:0:7}-${HEAD:0:7}
    if [ -e "$WORK" ] && [ -n "$(ls -A "$WORK")" ]; then
        fatal "work folder $WORK is not empty"
    fi
    mkdir -p "$WORK"/{base,head,report,fixture,no-roms} || fatal "cannot create $WORK"
    WORK=$(cd "$WORK" && pwd -P)
    # the path is replaced with sed when normalizing the output
    [[ "$WORK" =~ ^[A-Za-z0-9._/+-]+$ ]] || fatal "use a work folder path with only letters, digits and ._/+-"
    # fixed dummy beta key: never the real one, as reports get posted
    printf 'JTGC-dummy-beta-key-for-reports-' > "$WORK/fixture/beta.bin"
    # workers run a copy, so editing or checking out the script during a run is safe
    mkdir -p "$WORK/tool"
    cp "$SELF" "$(dirname "$SELF")/gen-compare-funcs" "$WORK/tool/"
    SELF=$WORK/tool/$(basename "$SELF")
    if [ $NO_MRA = 0 ] && [ $NO_MD5 = 0 ] && [ ! -d "$ROMS" ]; then
        echo "gen-compare.sh: $ROMS not found, using --no-md5" >&2
        NO_MD5=1
    fi
    PHASES="" WORKERS=""
}

timed() {
    local name=$1 t0
    shift
    t0=$(date +%s)
    echo "== $name" >&2
    "$@" || fatal "$name failed"
    PHASES+="$name=$(( $(date +%s) - t0 )) "
}

########################################################################
# Worktrees and binaries

# One side after the other: git worktree add and the submodule clones write
# to the shared repository
prepare_trees() {
    local side commit
    for side in base head; do
        [ $side = base ] && commit=$BASE || commit=$HEAD
        prepare_tree $side "$commit" > "$WORK/$side/tree.log" 2>&1 ||
            { cat "$WORK/$side/tree.log" >&2; return 1; }
    done
}

prepare_tree() {
    local side=$1 commit=$2 tree=$WORK/$1/tree
    git -C "$REPO" worktree add --detach "$tree" "$commit" || return 1
    # cleanup removes exactly this worktree registration, nothing else
    git -C "$tree" rev-parse --absolute-git-dir > "$WORK/$side/.tree-gitdir" || return 1
    init_submodules "$tree" "$REPO" || return 1
    if git -C "$tree" submodule status --recursive | grep -q '^[-+U]'; then
        echo "submodules not checked out cleanly"; return 1
    fi
    if [ -n "$(git -C "$tree" submodule foreach --recursive --quiet 'git status --porcelain')" ]; then
        echo "submodules are not clean"; return 1
    fi
    if [ -n "$(git_status "$tree" cores rom)" ]; then
        echo "the new tree has untracked files in cores or rom"; return 1
    fi
}

# init_submodules <checkout> <reference checkout>
# Clones each submodule with its URL given on the command line, so the shared
# repository configuration is not changed. Objects are borrowed from the
# reference checkout when it has the submodule.
init_submodules() {
    local dir=$1 ref=$2 key path name url refarg list
    [ -f "$dir/.gitmodules" ] || return 0
    # no match (status 1) means a .gitmodules without submodules
    list=$(git config -f "$dir/.gitmodules" --get-regexp '^submodule\..*\.path$')
    [ $? -le 1 ] || return 1
    while read -r key path; do
        [ -n "$path" ] || continue
        # .gitmodules may list paths that are no longer submodules
        [ -n "$(git -C "$dir" ls-files -s -- "$path" | grep '^160000 ')" ] || continue
        name=${key#submodule.}
        name=${name%.path}
        url=$(git -C "$ref" config --get "submodule.$name.url" 2> /dev/null ||
            git config -f "$dir/.gitmodules" --get "submodule.$name.url") || return 1
        refarg=()
        [ -e "$ref/$path/.git" ] && refarg=(--reference "$ref/$path")
        git -C "$dir" -c protocol.file.allow=always -c "submodule.$name.url=$url" \
            -c "submodule.$name.active=true" submodule update "${refarg[@]}" -- "$path" < /dev/null ||
            return 1
        init_submodules "$dir/$path" "$ref/$path" || return 1
    done <<< "$list"
}

# With -uall, the default (traditional) --ignored mode lists every file in an
# ignored folder; --ignored=matching would list only the folder
git_status() {
    local tree=$1
    shift
    GIT_OPTIONAL_LOCKS=0 git -C "$tree" status --porcelain=v1 -z --ignored -uall -- "$@" |
        tr '\0' '\n' | LC_ALL=C sort
}

# hashed_status <tree> <paths...>
# git_status lines, each followed by a tab and the content of the entry: the
# MD5 of a file, link:<target> for a symbolic link, or - when it is missing.
# A step that rewrites a file that is already untracked, ignored or modified
# changes its line, so it is captured as well.
hashed_status() {
    local tree=$1 list line path k=0 j=0 sums=() ids=() files=()
    list=$(git_status "$@") || return 1
    [ -n "$list" ] || return 0
    while IFS= read -r line; do
        path=$tree/${line:3}
        if [ -L "$path" ]; then
            ids+=("link:$(readlink -- "$path")") || return 1
        elif [ -f "$path" ]; then
            ids+=(@) files+=("$path")
        else
            ids+=(-)
        fi
    done <<< "$list"
    if [ ${#files[@]} -gt 0 ]; then
        mapfile -d '' -t sums < <(md5sum -z -- "${files[@]}")
        [ ${#sums[@]} = ${#files[@]} ] || { echo "md5sum failed in $tree" >&2; return 1; }
    fi
    while IFS= read -r line; do
        if [ "${ids[k]}" = @ ]; then
            printf '%s\t%s\n' "$line" "${sums[j]:0:32}"
            j=$((j+1))
        else
            printf '%s\t%s\n' "$line" "${ids[k]}"
        fi
        k=$((k+1))
    done <<< "$list" | LC_ALL=C sort
}

# path of a hashed_status line
line_path() {
    local path=${1:3}
    printf '%s\n' "${path%$'\t'*}"
}

build_all() {
    local pid rc=0
    build_side base &
    pid=$!
    build_side head || rc=1
    wait $pid || rc=1
    return $rc
}

build_side() {
    mkdir -p "$WORK/$1/bin"
    (cd "$WORK/$1/tree/modules/jtframe/src/jtframe" &&
        GOWORK=off go build -o "$WORK/$1/bin/jtframe" .) || { echo "go build failed for $1" >&2; return 1; }
}

########################################################################
# Environment

# Both sides get the same time and commit, so they cancel out. A side whose
# jtframe does not read the variables uses the clock and git, and the
# legacy masks hide the values.
choose_overrides() {
    local now=$T0
    supports base && SUP_BASE=1 || SUP_BASE=0
    supports head && SUP_HEAD=1 || SUP_HEAD=0
    EPOCH=$(git -C "$REPO" show -s --format=%ct "$BASE")
    COMMIT_BASE=$BASE COMMIT_HEAD=$BASE EPOCH_BASE=$EPOCH EPOCH_HEAD=$EPOCH GC_LEGACY=0
    if [ $NO_OVERRIDES = 1 ]; then
        EPOCH=$now COMMIT_BASE="" COMMIT_HEAD="" EPOCH_BASE="" EPOCH_HEAD="" GC_LEGACY=1
    elif [ $SUP_BASE = 0 ] || [ $SUP_HEAD = 0 ]; then
        EPOCH=$now EPOCH_BASE=$now EPOCH_HEAD=$now GC_LEGACY=1
    fi
    [ $SUP_BASE = 0 ] && COMMIT_BASE="" EPOCH_BASE=""
    [ $SUP_HEAD = 0 ] && COMMIT_HEAD="" EPOCH_HEAD=""
    local each
    GC_COMMITS=""
    for each in "$BASE" "$HEAD"; do
        GC_COMMITS+="${each:0:7} $((16#${each:0:7})) "
    done
}

supports() {
    grep -qs SOURCE_DATE_EPOCH "$WORK/$1/tree/modules/jtframe/src/jtframe/common/"*.go
}

list_cores() {
    local side core all=
    if [ -n "$CORES_ARG" ]; then
        all=${CORES_ARG//,/ }
        for core in $all; do
            [ -e "$WORK/base/tree/cores/$core/cfg/macros.def" ] ||
            [ -e "$WORK/head/tree/cores/$core/cfg/macros.def" ] || fatal "unknown core $core"
        done
    else
        for side in base head; do
            for core in "$WORK/$side/tree/cores"/*/cfg/macros.def; do
                core=${core%/cfg/macros.def}
                all+=" ${core##*/}"
            done
        done
    fi
    CORES=$(printf '%s\n' $all | LC_ALL=C sort -u | tr '\n' ' ')
    CORES=${CORES% }
}

save_state() {
    declare -p WORK REPO BASE HEAD TARGETS MODES NO_MD5 ROMS EPOCH \
        COMMIT_BASE COMMIT_HEAD EPOCH_BASE EPOCH_HEAD > "$WORK/state.sh"
    export GC_STATE=$WORK/state.sh
}

########################################################################
# Workers: one core of one side

worker() {
    local kind=$1 side=$2 core=$3 rc
    # shellcheck source=/dev/null
    source "$GC_STATE" || return 1
    TREE=$WORK/$side/tree OUT=$WORK/$side/out BIN=$WORK/$side/bin/jtframe SIDE=$side
    CORE=$core STEPS=$WORK/$side/steps/$core.$kind
    if [ $side = base ]; then
        SIDE_EPOCH=$EPOCH_BASE SIDE_COMMIT=$COMMIT_BASE
    else
        SIDE_EPOCH=$EPOCH_HEAD SIDE_COMMIT=$COMMIT_HEAD
    fi
    mkdir -p "$WORK/$side/steps" || return 1
    : > "$STEPS" || return 1
    case $kind in
        mra) mra_core;;
        gen) gen_core;;
        *) echo "bad worker $kind" >&2; return 2;;
    esac
    rc=$?
    if [ $rc != 0 ]; then
        echo "gen-compare.sh: $kind worker failed for $side $core" >&2
        return $rc
    fi
    : > "$STEPS.done"
}

# run_step <folder> <step> <jtbin> jtframe arguments...
run_step() {
    local dir=$1 step=$2 jtbin=$3
    shift 3
    local env=(PATH="/usr/local/bin:/usr/bin:/bin:$HOME/.local/bin" HOME="$HOME"
        LANG=C.UTF-8 TZ=UTC JTROOT="$TREE" JTFRAME="$TREE/modules/jtframe"
        CORES="$TREE/cores" MODULES="$TREE/modules" JTBIN="$jtbin"
        JTUTIL="$WORK/fixture")
    [ -n "$SIDE_EPOCH" ] && env+=(SOURCE_DATE_EPOCH="$SIDE_EPOCH")
    [ -n "$SIDE_COMMIT" ] && env+=(JTFRAME_SOURCE_COMMIT="$SIDE_COMMIT")
    # check_steps looks for the exit code of every step listed here
    printf '%s\n' "${dir#"$OUT"/}/$step" >> "$STEPS" || return 1
    mkdir -p "$dir" || return 1
    (cd "$dir" || exit 1
        env -i "${env[@]}" "$BIN" "$@" > "$step.stdout" 2> "$step.stderr"
        echo $? > "$step.rc")
}

snapshot() {
    hashed_status "$TREE" "cores/$CORE"
}

# capture <previous snapshot> <current snapshot> <step folder>
# Copies the files that the step wrote to <step folder>/tree and lists the
# files that it deleted in <step folder>/tree-deleted.txt
capture() {
    local line path deleted=()
    while IFS="" read -r path; do
        if [ -e "$TREE/$path" ] || [ -L "$TREE/$path" ]; then
            mkdir -p "$3/tree/$(dirname "$path")" || return 1
            cp -a "$TREE/$path" "$3/tree/$path" || return 1
        else
            deleted+=("$path")
        fi
    done < <(LC_ALL=C comm -3 "$1" "$2" | sed 's/^\t//' | while IFS="" read -r line; do
        line_path "$line"
    done | LC_ALL=C sort -u)
    [ ${#deleted[@]} = 0 ] || printf '%s\n' "${deleted[@]}" > "$3/tree-deleted.txt"
}

# backup <snapshot> <folder>: copies the files in the snapshot, the files of
# the core folder that are untracked, ignored or modified
backup() {
    local line path
    rm -rf -- "${2:?}" || return 1
    mkdir -p "$2" || return 1
    while IFS="" read -r line; do
        path=$(line_path "$line")
        [ -e "$TREE/$path" ] || [ -L "$TREE/$path" ] || continue
        mkdir -p "$2/$(dirname "$path")" || return 1
        cp -a "$TREE/$path" "$2/$path" || return 1
    done < "$1"
}

# restore <snapshot> <backup folder>: back to the snapshot state without
# git checkout/clean, which would take the index lock that the other
# workers of the same tree need. Fails if the state differs afterwards.
restore() {
    local now=$1.now line path
    snapshot > "$now" || return 1
    LC_ALL=C comm -3 "$1" "$now" | sed 's/^\t//' | while IFS="" read -r line; do
        line_path "$line"
    done | LC_ALL=C sort -u | while IFS="" read -r path; do
        rm -f -- "${TREE:?}/${path:?}" || return 1
        # the step may have deleted the folder too
        mkdir -p "$(dirname "$TREE/$path")" || return 1
        if [ -e "$2/$path" ] || [ -L "$2/$path" ]; then
            cp -a "$2/$path" "$TREE/$path" || return 1
        elif git -C "$TREE" cat-file -e "HEAD:$path" 2> /dev/null; then
            git -C "$TREE" show "HEAD:$path" > "$TREE/$path" || return 1
            if [ "$(git -C "$TREE" ls-tree --format='%(objectmode)' HEAD -- "$path")" = 100755 ]; then
                chmod +x "$TREE/$path" || return 1
            fi
        fi
    done || return 1
    find "$TREE/cores/$CORE" -mindepth 1 -type d -empty -delete || return 1
    snapshot > "$now" || return 1
    if ! cmp -s "$1" "$now"; then
        echo "cannot restore cores/$CORE in $TREE:" >&2
        LC_ALL=C comm -3 "$1" "$now" >&2
        return 1
    fi
    rm -f -- "$now"
}

mra_core() {
    [ -e "$TREE/cores/$CORE/cfg/mame2mra.toml" ] || return 0
    local mode dir args snap=$OUT/$CORE/.snap rc=0
    mkdir -p "$OUT/$CORE" || return 1
    for mode in nodbg dbg; do
        [[ " $MODES " = *" $mode "* ]] || continue
        dir=$OUT/$CORE/mra/$mode/mra
        args=(mra "$CORE" --git --skipROM)
        if [ $mode = nodbg ]; then
            args+=(--nodbg)
            if [ "$NO_MD5" = 0 ]; then args+=(--md5 --path "$ROMS"); else args+=(--path "$WORK/no-roms"); fi
        else
            args+=(--path "$WORK/no-roms")
        fi
        snapshot > "$snap.0" || rc=1
        run_step "$dir" mra "$dir/jtbin" "${args[@]}" || rc=1
        snapshot > "$snap.1" || rc=1
        capture "$snap.0" "$snap.1" "$dir" || rc=1
    done
    rm -f -- "$snap".* || rc=1
    return $rc
}

# Any failure of the worker itself, not of a jtframe step, is returned
gen_core() {
    [ -e "$TREE/cores/$CORE/cfg/macros.def" ] || return 0
    local target mode snap=$OUT/$CORE/.snap orig=$OUT/$CORE/.orig rc=0
    mkdir -p "$OUT/$CORE" || return 1
    snapshot > "$snap.0" || return 1
    backup "$snap.0" "$orig" || return 1
    for target in $TARGETS; do
        for mode in $MODES; do
            gen_variant "$target" "$mode" || rc=1
            # a core folder that cannot be restored would spoil the next variant
            restore "$snap.0" "$orig" || return 1
        done
    done
    rm -rf -- "$snap".* "${orig:?}" || rc=1
    return $rc
}

gen_variant() {
    local target=$1 mode=$2 nd="" fmt dir tpl rc=0
    [ $mode = nodbg ] && nd=--nodbg
    dir=$OUT/$CORE/$target/$mode
    tpl=$TREE/modules/jtframe/target/$target/$target
    local def="JTFRAME_TIMESTAMP=$EPOCH" nojtbin=$WORK/$SIDE/no-jtbin
    for fmt in $GC_CFGSTR_FORMATS; do
        run_step "$dir/cfgstr-$fmt" "cfgstr-$fmt" "$nojtbin" cfgstr "$CORE" $nd \
            --target="$target" --def "$def" --output "$fmt" || rc=1
    done
    run_step "$dir/parse-qpf" parse-qpf "$nojtbin" parse "$CORE" "$tpl.qpf" \
        --target="$target" --def "$def" --output "$CORE.qpf" || rc=1
    run_step "$dir/parse-qsf" parse-qsf "$nojtbin" parse "$CORE" "$tpl.qsf" \
        --target="$target" --def "$def" --output "$CORE.qsf" || rc=1
    if [ -e "$TREE/cores/$CORE/cfg/msg" ]; then
        run_step "$dir/msg" msg "$nojtbin" msg "$CORE" || rc=1
    fi
    tree_step "$dir/mem" mem mem.yaml mem "$CORE" --target="$target" $nd || rc=1
    tree_step "$dir/mmr" mmr "" mmr "$CORE" || rc=1
    tree_step "$dir/files-syn" files-syn "" files syn "$CORE" --target="$target" || rc=1
    if [ $mode = dbg ]; then gen_sim "$target" "$dir/sim" || rc=1; fi
    return $rc
}

# tree_step <folder> <step> <required cfg file> jtframe arguments...
# Captures the files that the step writes to the checkout
tree_step() {
    local dir=$1 step=$2 cfg=$3 snap=$OUT/$CORE/.snap
    shift 3
    if [ -n "$cfg" ] && [ ! -e "$TREE/cores/$CORE/cfg/$cfg" ]; then return 0; fi
    snapshot > "$snap.a" || return 1
    run_step "$dir" "$step" "$WORK/$SIDE/no-jtbin" "$@" || return 1
    snapshot > "$snap.b" || return 1
    capture "$snap.a" "$snap.b" "$dir"
}

# the steps of jtsim, in one folder
gen_sim() {
    local target=$1 dir=$2 snap=$OUT/$CORE/.snap nojtbin=$WORK/$SIDE/no-jtbin rc=0
    snapshot > "$snap.a" || return 1
    if [ -e "$TREE/cores/$CORE/cfg/mem.yaml" ]; then
        shared_step "$dir" sim-mem "$nojtbin" mem "$CORE" --target "$target" --local || rc=1
    fi
    shared_step "$dir" sim-mmr "$nojtbin" mmr "$CORE" || rc=1
    shared_step "$dir" sim-files "$nojtbin" files sim "$CORE" --rel --local --target "$target" \
        --macro SIMULATION,VERILATOR || rc=1
    shared_step "$dir" sim-cfgstr "$nojtbin" cfgstr "$CORE" --target="$target" \
        --output=verilator --def=SIMULATION,VERILATOR || rc=1
    snapshot > "$snap.b" || return 1
    capture "$snap.a" "$snap.b" "$dir" || rc=1
    return $rc
}

# run_step in a folder shared by several steps. <step>.files lists the
# files that the step adds, so failed_on_both drops only those
shared_step() {
    local dir=$1 step=$2 before after added
    mkdir -p "$dir" || return 1
    before=$(ls -A "$dir") || return 1
    run_step "$@" || return 1
    after=$(ls -A "$dir") || return 1
    added=$(LC_ALL=C comm -13 <(LC_ALL=C sort <<< "$before") <(LC_ALL=C sort <<< "$after") |
        grep -vxF -e "$step.rc" -e "$step.stdout" -e "$step.stderr" -e "$step.files")
    printf '%s' "${added:+$added$'\n'}" > "$dir/$step.files"
}

########################################################################
# Phases

run_mra_phase() {
    [ $NO_MRA = 1 ] && return 0
    local core side slow=() rest=()
    for core in $CORES; do
        if [[ " $GC_SLOW_MRA " = *" $core "* ]]; then slow+=("$core"); else rest+=("$core"); fi
    done
    for core in "${slow[@]}" "${rest[@]}"; do
        for side in base head; do echo "$side $core"; done
    done > "$WORK/mra-jobs.txt" || return 1
    # A fresh tree has no rom/ folder. jtframe mra writes the Pocket copy
    # script there only if it exists, so cores running before the first
    # core that creates it would lose the script at random
    for side in base head; do mkdir -p "$WORK/$side/tree/rom" || return 1; done
    run_workers mra "$MRA_JOBS" "$WORK/mra-jobs.txt" || return 1
    for side in base head; do capture_rom $side || return 1; done
}

# run_workers <kind> <jobs> <job list>
# xargs runs in the background, so a signal runs the traps at once, and in
# its own session, so stop_jobs ends the workers and their jtframe calls too
run_workers() {
    local rc
    setsid xargs -r -L1 -P "$2" -a "$3" bash "$SELF" --worker "$1" < /dev/null &
    WORKERS=$!
    wait "$WORKERS"
    rc=$?
    WORKERS=""
    return $rc
}

# jtframe mra writes NVRAM, DIP and copy scripts to $JTROOT/rom for all cores
capture_rom() {
    local dir=$WORK/$1/out/_rom/mra/all/mra path
    git_status "$WORK/$1/tree" rom | cut -c4- | while IFS="" read -r path; do
        mkdir -p "$dir/tree/$(dirname "$path")" || return 1
        cp -a "$WORK/$1/tree/$path" "$dir/tree/$path" || return 1
    done
}

run_gen_phase() {
    local core side
    # each worker restores its own core folder, so cores/ must end as it starts
    for side in base head; do
        hashed_status "$WORK/$side/tree" cores > "$WORK/$side/cores-before-gen.txt" || return 1
    done
    for core in $CORES; do
        for side in base head; do echo "$side $core"; done
    done > "$WORK/gen-jobs.txt" || return 1
    run_workers gen "$JOBS" "$WORK/gen-jobs.txt"
}

# check_steps <side>: every worker finished, and every step that it started
# left its exit code. Otherwise the outputs of both sides could match only
# because both are missing.
check_steps() {
    local side=$1 core kind step tree=$WORK/$1/tree steps=$WORK/$1/steps bad=0
    for core in $CORES; do
        for kind in mra gen; do
            if [ $kind = mra ]; then
                { [ $NO_MRA = 1 ] || [ ! -e "$tree/cores/$core/cfg/mame2mra.toml" ]; } && continue
            else
                [ -e "$tree/cores/$core/cfg/macros.def" ] || continue
            fi
            if [ ! -e "$steps/$core.$kind.done" ] || [ ! -s "$steps/$core.$kind" ]; then
                echo "the $kind worker did not finish for $side $core" >&2
                bad=1
                continue
            fi
            while IFS= read -r step; do
                [ -f "$WORK/$side/out/$step.rc" ] && continue
                echo "no exit code for $side $step" >&2
                bad=1
            done < "$steps/$core.$kind"
        done
    done
    [ $bad = 0 ] || fatal "steps missing in the $side output"
}

# Nothing may be written outside cores/ and rom/
check_leaks() {
    local tree=$WORK/$1/tree list=$WORK/report/leaks-$1.txt
    git_status "$tree" . > "$list.all" || fatal "git status failed in $tree"
    grep -vE '^.. (cores|rom)/' "$list.all" > "$list"
    [ -e "$WORK/$1/no-jtbin" ] && echo "JTBIN written in generator steps: $WORK/$1/no-jtbin" >> "$list"
    # a step that writes to the folder of another core is not restored
    hashed_status "$tree" cores > "$list.cores" || fatal "git status failed in $tree"
    LC_ALL=C comm -3 "$WORK/$1/cores-before-gen.txt" "$list.cores" |
        sed 's/^/left in cores\/ by the generator phase: /' >> "$list"
    rm -f -- "$list.all" "$list.cores"
    if [ -s "$list" ]; then
        cat "$list" >&2
        fatal "files written outside their place in the $1 tree, see $list"
    fi
    rm -f -- "$list"
}

# Any failure here returns 1, so timed stops with status 2
compare_sides() {
    local side pid pids=() rc=0 r=$WORK/report n=$WORK/norm
    export GC_LEGACY GC_COMMITS GC_JOBS=$JOBS GC_NO_MRA=$NO_MRA
    for side in base head; do
        mkdir -p "$WORK/$side/out" || return 1
        normalize_tree "$WORK/$side/out" "$n/$side" "$WORK/$side/tree" "$WORK/$side" &
        pids+=($!)
    done
    for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
    [ $rc = 0 ] || { echo "normalization failed" >&2; return 1; }
    failed_on_both "$n/base" "$n/head" "$r/failed-on-both.txt" || return 1
    unexpected_failures "$r/failed-on-both.txt" "$r/unexpected-failures.txt" "$n/base" || return 1
    compare_trees "$n/base" "$n/head" "$r/files.txt" || return 1
    write_diffs "$n/base" "$n/head" "$r/files.txt" "$r/diffs" || return 1
    rom_md5 "$n/base" "$n/head" "$r/rom-md5.txt" || return 1
    if [ "$BASE" = "$HEAD" ]; then cp "$r/files.txt" "$r/nondeterminism.txt" || return 1; fi
}

measure_disk() {
    DISK=$(du -sh "$WORK" 2>/dev/null | cut -f1)
}

########################################################################
# Report

write_report() {
    local r=$WORK/report cols="mra $TARGETS" total failed unexpected md5
    total=$(wc -l < "$r/files.txt")
    failed=$(wc -l < "$r/failed-on-both.txt")
    unexpected=$(wc -l < "$r/unexpected-failures.txt")
    md5=$(wc -l < "$r/rom-md5.txt")
    {
        echo "# Generator output comparison"
        echo
        echo "| | |"
        echo "|-|-|"
        echo "| base | \`${BASE:0:9}\` $(git -C "$REPO" show -s --format=%s "$BASE") |"
        echo "| head | \`${HEAD:0:9}\` $(git -C "$REPO" show -s --format=%s "$HEAD") |"
        echo "| cores | $(wc -w <<< "$CORES") |"
        echo "| targets | $TARGETS |"
        echo "| modes | $MODES |"
        echo "| mra | $(mra_note) |"
        echo "| masks | $(mask_note) |"
        echo "| failed on both sides | $failed steps, $unexpected not expected (failed-on-both.txt) |"
        echo "| runtime | $(( $(date +%s) - T0 )) s ($PHASES) |"
        echo "| disk | $DISK |"
        echo
        if [ "$total" = 0 ]; then
            echo "No differences."
        else
            summary_table "$r/files.txt" "$cols" "$CORES"
            echo
            echo "Cells: differing files as dbg/nodbg; = means identical."
            echo
            echo "## By output"
            echo
            output_table "$r/files.txt"
        fi
        if [ "$unexpected" != 0 ]; then
            echo
            echo "## Steps failing on both sides that are not expected"
            echo
            echo "Their output is not compared."
            echo
            echo '```'
            head -n 50 "$r/unexpected-failures.txt"
            echo '```'
        fi
        echo
        echo "Differing files: $total. Failed on both sides: $failed ($unexpected not expected). \`.rom\` MD5 changed: $md5 sets."
    } > "$r/summary.md"
    if [ -n "$SUMMARY" ]; then head -c 60000 "$r/summary.md" > "$SUMMARY"; fi
    cat "$r/summary.md"
    echo
    echo "Report: $r"
}

mra_note() {
    if [ $NO_MRA = 1 ]; then echo "skipped"
    elif [ $NO_MD5 = 1 ]; then echo "without asm_md5"
    else echo "with asm_md5"; fi
}

mask_note() {
    local note="paths, Go log time, as31 temp names, sorted stderr and cfgstr macro lists"
    if [ $NO_OVERRIDES = 1 ]; then
        note+="; legacy time and commit masks (--no-overrides)"
    elif [ "$GC_LEGACY" = 1 ]; then
        note+="; legacy time and commit masks (a commit without SOURCE_DATE_EPOCH support)"
    else
        note+="; SOURCE_DATE_EPOCH=$EPOCH JTFRAME_SOURCE_COMMIT=${BASE:0:7}"
    fi
    echo "$note"
}

finish() {
    if [ -s "$WORK/report/unexpected-failures.txt" ]; then
        fatal "steps failed on both sides that are not expected, see $WORK/report/unexpected-failures.txt"
    fi
    if [ -s "$WORK/report/files.txt" ]; then exit 1; fi
    exit 0
}

cleanup() {
    local rc=$? side
    trap - EXIT INT TERM
    stop_jobs
    if [ $KEEP = 1 ]; then
        keep_note
        return $rc
    fi
    for side in base head; do remove_tree $side; done
    return $rc
}

# The workers run in their own process group (run_workers), which gets
# 5 s to end before it is killed
stop_jobs() {
    local pids k
    if [ -n "${WORKERS:-}" ]; then
        kill -TERM -- -"$WORKERS" 2> /dev/null
        for k in $(seq 50); do
            kill -0 -- -"$WORKERS" 2> /dev/null || break
            sleep 0.1
        done
        kill -KILL -- -"$WORKERS" 2> /dev/null
    fi
    pids=$(jobs -p)
    [ -n "$pids" ] && kill $pids 2> /dev/null
    wait
}

# remove_tree <side>: deletes the worktree of this run and its registration
# in the repository, the targeted equivalent of git worktree prune
remove_tree() {
    local rec=$WORK/$1/.tree-gitdir gitdir common
    [ -f "$rec" ] || return 0
    gitdir=$(cat "$rec")
    common=$(git -C "$REPO" rev-parse --path-format=absolute --git-common-dir)
    rm -rf -- "$WORK/$1/tree"
    case "$gitdir" in
        "$common"/worktrees/?*) rm -rf -- "$gitdir";;
        *) echo "gen-compare.sh: not removing unexpected git folder $gitdir" >&2;;
    esac
    rm -f -- "$rec"
}

keep_note() {
    local side
    echo "Trees kept. To remove them:" >&2
    for side in base head; do
        [ -f "$WORK/$side/.tree-gitdir" ] &&
            echo "  rm -rf $WORK/$side/tree $(cat "$WORK/$side/.tree-gitdir")" >&2
    done
}

SELF=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/$(basename -- "${BASH_SOURCE[0]}")
source "$(dirname -- "$SELF")/gen-compare-funcs"
main "$@"
