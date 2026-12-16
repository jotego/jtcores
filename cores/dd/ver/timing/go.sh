#!/bin/bash

iverilog test.v ../../hdl/jtdd_timing.v \
    -s test -o sim && sim -lxt
