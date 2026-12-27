#!/bin/bash

main() {
    iverilog -D SIMULATION -D JTFRAME_MCLK=48000000 \
        test.v ../../hdl/jtoutrun_pcm.v $JTFRAME/hdl/ram/*.v \
        $JTFRAME/hdl/clocking/*.v $JTFRAME/hdl/jtframe_bcd_cnt.v \
        -s test -o sim || return $?
    vvp sim
    local sim_status=$?
    rm -f sim
    return $sim_status
}

main "$@"
