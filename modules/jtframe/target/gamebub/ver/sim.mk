# SPDX-License-Identifier: GPL-3.0-or-later
SHELL := /bin/bash
target := $(JTFRAME)/target/gamebub
ver := $(target)/ver
work := $(CURDIR)/obj_dir/gamebub

.PHONY: sdram model memory
# Exercise the same pin adapter as jtsim, including the nominal clocks
# that cfgstr leaves out of defmacros.h.
model:
	@mkdir -p $(work)
	@set -e; cd $(work); \
	for mirror in "" -D_GAMEBUB_SDRAM_MIRROR; do for cfg in 48 96 66666666 66666667; do \
	    case $$cfg in \
	        48) flags="" ;; \
	        96) flags="-D_JTFRAME_SDRAM96=1" ;; \
	        *) flags="-D_JTFRAME_SDRAM96=1 -D_JTFRAME_MCLK=$$cfg" ;; \
	    esac; \
	    $(CXX) -std=c++17 -O2 -Wall -Wextra -I$(JTFRAME)/verilator -I$(ver) \
	        -D_GAMEBUB $$mirror -D_JTFRAME_SHIFT=1 -D_JTFRAME_180SHIFT=0 $$flags \
	        $(ver)/sdram_model_test.cpp $(JTFRAME)/verilator/sdram.cpp -o sdram_model_test; \
	    ./sdram_model_test; \
	done; done

# Test both pll7159 modes and the two integer Hz values around 15 ns.
# Keep HF fixed across the threshold so only JTFRAME_MCLK determines waits.
sdram:
	@mkdir -p $(work)
	@set -eo pipefail; cd $(work); \
	for mode in interleave mirror; do for clock in 0:40000000 0:57291667 1:96022727 1:114583333 1:66666666 1:66666667; do \
	    fast=$${clock%:*}; hz=$${clock#*:}; \
	    div=$$((hz>90000000 ? 62500 : 31250)); period=$$(((hz+div/2)/div)); \
	    flags=""; aw=$$((22+fast)); \
	    if [[ $$mode == mirror ]]; then flags=-DGAMEBUB_SDRAM_MIRROR; aw=22; fi; \
	    for ap in 0 1; do for bl0 in 2 4; do for bl1 in 2 4; do \
	        iverilog -g2012 -DJTFRAME_SIM_DQ_OE -DJTFRAME_MCLK=$$hz -DJTFRAME_RFSH_M=$$period -s sdram_tb -Psdram_tb.HF=$$fast \
	            -Psdram_tb.BL0=$$bl0 -Psdram_tb.BL1=$$bl1 \
	            $$flags -Psdram_tb.AW=$$aw -Psdram_tb.AP=$$ap -Psdram_tb.ACCESS=$$((3+3*ap)) \
	            -o sdram.vvp $(ver)/{sdram_tb,w9825g6kh}.sv $(target)/hdl/jtframe_gamebub_sdram_$$mode.sv \
	            $(JTFRAME)/hdl/ver/mt48lc16m16a2.v; \
	        vvp sdram.vvp | tee sdram.log; grep -q '^PASS Game Bub' sdram.log; \
	    done; done; done; \
	done; done

memory: sdram model
	@mkdir -p $(work)
	@set -eo pipefail; cd $(work); \
	for ac in 3.0 6.0; do \
	    iverilog -g2012 -DJTFRAME_SIM_DQ_OE -s memory_tb -Pmemory_tb.ACCESS=$$ac -o memory.vvp \
	        $(ver)/{memory_tb,w9825g6kh,is61wv25616}.sv $(JTFRAME)/hdl/ver/mt48lc16m16a2.v; \
	    vvp memory.vvp | tee memory.log; grep -q '^PASS Game Bub' memory.log; \
	done
