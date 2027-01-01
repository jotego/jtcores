#!/bin/bash

main() {
    set -eu
    source "$JTFRAME/bin/jtcore-funcs"
    test_dir=$(mktemp -d)
    trap 'rm -rf -- "$test_dir"' EXIT
    cd "$test_dir"
    TARGET=mister BUILD_MODE=auto corename=probe LOG="$test_dir/build.log" SIM=FALSE
    MODULES="$test_dir/modules" PRJPATH="$test_dir/core"
    mkdir -p "$MODULES" "$PRJPATH/cfg"
    echo 'set_clock_groups -asynchronous' > "$MODULES/test.sdc"
    MOCK_RAPID_STATUS=0 MOCK_COMPILE_STATUS=0
    generate_project
    printf 'set_global_assignment -name VERILOG_FILE first.v\nset_global_assignment -name VERILOG_FILE second.v\n' > files.qip
    echo 'keep_other_setting=on' > quartus.ini

    BUILDDIR=$test_dir CLEAN_BUILD=0 MACROS=
    cache_build_timestamp
    printf '12345\n' > .jtcore-timestamp
    MACROS=
    cache_build_timestamp
    [[ "$BUILD_TIMESTAMP" = 12345 && "$MACROS" = *JTFRAME_TIMESTAMP=12345* ]]
    MACROS='JTFRAME_TIMESTAMP=67890'
    cache_build_timestamp
    [[ "$MACROS" = JTFRAME_TIMESTAMP=67890 ]]
    CLEAN_BUILD=1 MACROS=
    cache_build_timestamp
    [[ "$BUILD_TIMESTAMP" != 12345 ]]
    echo 'PASS cached, explicit, and clean build timestamps'

    compile_quartus
    [[ "$(tail -n 1 calls)" = compile && -s .jtcore-complete ]]
    ! grep -q PARTITION_ probe.qsf
    grep -q keep_other_setting=on quartus.ini
    generate_project
    compile_quartus
    [[ "$(tail -n 1 calls)" = recompile ]]
    echo 'PASS initial full build and subsequent Rapid Recompile'

    tac files.qip > reordered.qip
    mv reordered.qip files.qip
    generate_project
    compile_quartus
    [[ "$(tail -n 1 calls)" = recompile ]]
    echo 'PASS regenerated file-list ordering does not invalidate reuse'

    echo 'set_false_path -from test_clock' >> "$MODULES/test.sdc"
    generate_project
    compile_quartus
    [[ "$(tail -n 1 calls)" = compile ]]
    echo 'PASS changed shared constraints invalidate Rapid Recompile'

    echo 'set_global_assignment -name SDC_FILE extra.sdc' > "$PRJPATH/cfg/extra.qip"
    generate_project
    compile_quartus
    [[ "$(tail -n 1 calls)" = compile ]]
    echo 'PASS included QIP configuration changes invalidate Rapid Recompile'

    generate_project
    echo 'set_global_assignment -name SEED 2' >> probe.qsf
    compile_quartus
    [[ "$(tail -n 1 calls)" = compile ]]
    echo 'PASS changed settings use full compilation'

    BUILD_MODE=incremental
    generate_project
    compile_quartus
    grep -q PARTITION_HIERARCHY probe.qsf
    grep -q fitter_rapid_recompile=off quartus.ini
    [[ "$(tail -n 1 calls)" = compile ]]
    echo 'PASS incremental flow retains partitions'

    BUILD_MODE=auto
    generate_project
    echo 'set_instance_assignment -name PARTITION_HIERARCHY child -to u_child -section_id child' >> probe.qsf
    compile_quartus
    [[ "$RAPID_RECOMPILE" = 0 ]]
    grep -q u_child probe.qsf
    echo 'PASS child partitions select incremental flow'

    generate_project
    compile_quartus
    generate_project
    MOCK_RAPID_STATUS=1
    compile_quartus
    [[ "$(tail -n 2 calls | tr '\n' ' ')" = 'recompile compile ' ]]
    [[ -s "$test_dir/build.rapid.log" && -s .jtcore-complete ]]
    echo 'PASS failed Rapid Recompile falls back to full compilation'

    generate_project
    MOCK_COMPILE_STATUS=1
    if compile_quartus; then
        echo 'FAIL unsuccessful compilation was accepted' >&2
        exit 1
    fi
    [[ ! -e .jtcore-complete ]]
    echo 'PASS failed compilation invalidates completion marker'


    MOCK_COMPILE_STATUS=0 MOCK_RAPID_STATUS=0
    generate_project
    compile_quartus
    generate_project
    MOCK_UNSUPPORTED=1 MOCK_RAPID_STATUS=1
    compile_quartus
    [[ -s .jtcore-no-rapid ]]
    generate_project
    compile_quartus
    [[ "$RAPID_RECOMPILE" = 0 && "$(tail -n 1 calls)" = compile ]]
    echo 'PASS unsupported Rapid Recompile is remembered'

    MOCK_VERSION=20.1.2
    generate_project
    compile_quartus
    [[ "$RAPID_RECOMPILE" = 1 && ! -e .jtcore-no-rapid ]]
    echo 'PASS compiler changes clear unsupported capability cache'

    TARGET=mist
    generate_project
    compile_quartus
    [[ "$RAPID_RECOMPILE" = 0 ]]
    grep -q PARTITION_HIERARCHY probe.qsf
    echo 'PASS MiST retains the ordinary incremental flow'

    parse_args --clean --incremental
    [[ "$CLEAN_BUILD" = 1 && "$BUILD_MODE" = incremental ]]
    parse_args --rapid
    [[ "$BUILD_MODE" = auto ]]
    echo 'PASS compilation mode options'

    rm files.qip
    if compile_quartus; then
        echo 'FAIL missing generated file list was accepted' >&2
        exit 1
    fi
    echo 'PASS missing generated file list is rejected'

    echo 'Info (332146): Worst-case setup slack is -0.462' > cached.sta.rpt
    echo 'Info (332146): Worst-case hold slack is 0.243' >> cached.sta.rpt
    [[ "$(worst_negative_sta_slack cached.sta.rpt)" = -0.462 ]]
    echo 'PASS cached timing reports retain negative slack'

    local jtcore_path=$JTFRAME/bin/jtcore
    local entry_root=$test_dir/nocopy-entry
    mkdir -p "$entry_root/modules" "$entry_root/stub-bin" "$entry_root/cores/probe/cfg" "$entry_root/cores/probe/mister/output_files"
    ln -s "$JTFRAME" "$entry_root/modules/jtframe"
    printf 'CORENAME=JTPROBE\n' > "$entry_root/cores/probe/cfg/macros.def"
    cat > "$entry_root/stub-bin/jtframe" <<'EOF'
#!/bin/bash
[[ "$1" = cfgstr ]] || exit 91
printf 'CORENAME=JTPROBE\n'
EOF
    chmod +x "$entry_root/stub-bin/jtframe"
    # Exercise the normal Quartus path check without a compiler installation.
    mkdir -p "$entry_root/stub-bin/intelFPGA_lite"
    printf '#!/bin/sh\nexit 1\n' > "$entry_root/stub-bin/intelFPGA_lite/quartus_sh"
    chmod +x "$entry_root/stub-bin/intelFPGA_lite/quartus_sh"
    local PATH="$entry_root/stub-bin/intelFPGA_lite:$PATH"
    printf 'fixture-rbf\n' > "$entry_root/cores/probe/mister/output_files/jtprobe.rbf"
    local output
    output=$( (
        cd "$entry_root/cores/probe"
        JTROOT=$entry_root JTFRAME=$entry_root/modules/jtframe CORES=$entry_root/cores \
            JTBIN=$entry_root/release JTCORE_DEFAULT= OUTPUT_FOLDER= PATH=$entry_root/stub-bin:$PATH \
            "$jtcore_path" --skip --nocopy --target mister probe
    ) 2>&1) || { printf '%s\n' "$output" >&2; exit 1; }
    [[ "$output" != *'publish_mister_build_evidence: command not found'* ]]
    [[ -s "$entry_root/cores/probe/mister/output_files/jtprobe.rbf" && ! -e "$entry_root/release/mister/jtprobe.rbf" ]]
    echo 'PASS actual jtcore --skip --nocopy completion does not require build-evidence helper or copy the RBF'

    output=$( (
        cd "$entry_root/cores/probe"
        JTROOT=$entry_root JTFRAME=$entry_root/modules/jtframe CORES=$entry_root/cores \
            JTBIN=$entry_root/release JTCORE_DEFAULT= OUTPUT_FOLDER= PATH=$entry_root/stub-bin:$PATH \
            "$jtcore_path" --skip --target mister probe
    ) 2>&1) || { printf '%s\n' "$output" >&2; exit 1; }
    [[ "$output" != *'publish_mister_build_evidence: command not found'* ]]
    cmp -s "$entry_root/cores/probe/mister/output_files/jtprobe.rbf" "$entry_root/release/mister/jtprobe.rbf"
    echo 'PASS actual jtcore copy path preserves RBF bytes without build-evidence helper'
    (
        export JTROOT=$entry_root JTFRAME=$entry_root/modules/jtframe CORES=$entry_root/cores
        export JTCORE_DEFAULT= PATH=$entry_root/stub-bin:$PATH
        local build=$entry_root/cores/probe/mister
        "$jtcore_path" probe -t mister --skip --nocopy --output "$build" > "$LOG"
        [[ ! -e "$build/.jtcore-release" ]]
    )
    echo 'PASS MiSTer seed export needs only the RBF'
    local project=$entry_root/cores/probe/gamebub
    local build=$project/build/JTCore-gamebub_rev4
    local impl=$build/JTCore-gamebub_rev4.runs/impl_1
    local timing=$impl/top_handheld_timing_summary_postroute_physopted.rpt
    local package=$entry_root/release/gamebub/cores/JTFRAME.PROBE
    mkdir -p "$impl" "$project/metadata"
    echo bitstream > "$build/JTCore-gamebub_rev4.bit"
    echo core > "$project/metadata/core.json"
    echo files > "$project/metadata/files.json"
    echo settings > "$project/metadata/settings.json"
    (
        export JTROOT=$entry_root JTFRAME=$entry_root/modules/jtframe CORES=$entry_root/cores
        export JTCORE_DEFAULT= PATH=$entry_root/stub-bin:$PATH
        unset JTFRAME_NOSTA
        cd "$entry_root"
        if "$jtcore_path" probe -t gamebub --skip > "$LOG" 2>&1; then exit 1; fi
        grep -q 'No completed Game Bub build' "$LOG"
        echo JTPROBE > "$project/.jtcore-complete"
        # A passing intermediate report must never qualify the final bitstream.
        echo 'All user specified timing constraints are met.' > "$impl/top_handheld_timing_summary_routed.rpt"
        if "$jtcore_path" probe -t gamebub --skip > "$LOG" 2>&1; then exit 1; fi
        grep -q 'Vivado timing report' "$LOG"
        echo 'Timing constraints are not met.' > "$timing"
        if "$jtcore_path" probe -gamebub --skip > "$LOG" 2>&1; then exit 1; fi
        echo 'All user specified timing constraints are met.' > "$timing"
        "$jtcore_path" probe -t gamebub --skip --nocopy > "$LOG"
        [[ ! -e "$package" ]]
        "$jtcore_path" probe -t gamebub --skip > "$LOG"
        cmp "$build/JTCore-gamebub_rev4.bit" "$package/jtprobe.bit"
        cmp "$project/metadata/core.json" "$package/core.json"
        cmp "$project/metadata/files.json" "$package/files.json"
        cmp "$project/metadata/settings.json" "$package/settings.json"
        [[ ! -e "$package/default.ram" ]]
        "$jtcore_path" probe -t gamebub --skip --nocopy --output "$project" > "$LOG"
        [[ $(wc -l < "$project/.jtcore-release") -eq 4 ]]
        while IFS=$'\t' read -r src dst; do
            cmp "$project/$src" "$entry_root/release/$dst"
        done < "$project/.jtcore-release"
    )
    echo 'PASS Game Bub timing checks, --skip, --nocopy and release packaging'

}

generate_project() {
    cat > probe.qsf <<'EOF'
set_global_assignment -name FAMILY "Cyclone V"
set_global_assignment -name PARTITION_NETLIST_TYPE SOURCE -section_id Top
set_instance_assignment -name PARTITION_HIERARCHY root_partition -to | -section_id Top
EOF
}

quartus_sh() {
    if [[ "$1" = --version ]]; then
        echo "Quartus Prime Version ${MOCK_VERSION:-20.1.1}"
        return 0
    fi
    if [[ "$1" = -t ]]; then
        echo "project-open-close" >> calls
        sed -i 's/17.0.2 Standard Edition/20.1.1 Lite Edition/' "$BUILDDIR/$corename.qsf"
        return 0
    fi
    echo "$2" >> calls
    mkdir -p db incremental_db
    if [[ "$2" = recompile ]]; then
        if [[ "${MOCK_UNSUPPORTED:-0}" = 1 ]]; then
            echo 'Error (14711): Rapid Recompile is not supported in the Lite Edition.'
        else
            echo 'Quartus Prime Rapid Recompile was successful'
        fi
        return "$MOCK_RAPID_STATUS"
    fi
    echo 'Quartus Prime Full Compilation was successful'
    return "$MOCK_COMPILE_STATUS"
}


main "$@"
