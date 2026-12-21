# SPDX-License-Identifier: GPL-3.0-or-later
# Invoked by jtsim in cores/<core>/ver/<set>. Use the synthesis source
# selection so the arcade core, board and inout SDRAM pads are all present.
SHELL := /bin/bash
target := $(JTFRAME)/target/gamebub
ver := $(target)/ver
work := $(CURDIR)/obj_dir/gamebub
comma := ,
macros := $(subst $(comma), ,$(ALLMACROS))
defs := $(filter-out LINT DUMP DEEPDUMP DUMP_START=% DUMP_VIDEO MAXFRAME=% JTFRAME_SIM_DIPS=%,$(macros))
empty :=
space := $(empty) $(empty)
flags := -t gamebub --def='$(subst $(space),$(comma),$(strip JTFRAME_RELEASE $(defs)))' --undef='$(UNDEF)'
ram := $(firstword $(wildcard nvram.bin $(ROM)/$(SETNAME).ram $(ROM)/$(SETNAME).RAM $(ROM)/$(shell echo "$(SETNAME)" | tr a-z A-Z).RAM))
ifneq ($(TRACE_FROM_COMMAND_LINE),)
trace := --trace $(if $(filter DEEPDUMP,$(macros)),,--trace-depth 4)
endif

.PHONY: simulate chisel rtl check
check:
	@test "$(SIMULATOR)" = verilator || { echo "Game Bub requires Verilator with --timing"; exit 1; }
	@test -z "$(SKIPROM)$(SCENE)" || { echo "Game Bub does not support -skipROM or -scene"; exit 1; }

# Cache only the generated Chisel, never the core RTL. Compare the actual
# inputs so a different core, macro or framework change cannot reuse stale RTL.
chisel:
	@mkdir -p $(work)/chisel/src
	@set -e; cd $(work); \
	jtframe parse $(SYSNAME) $(target)/JTCore.scala.in $(flags) -o JTCore.scala; \
	if test -f generated/.complete && cmp -s JTCore.scala chisel/src/JTCore.scala && \
	   cmp -s $(target)/build.mill build.mill && diff -qr $(target)/framework framework >/dev/null; then exit 0; fi; \
	echo "Generating Game Bub Rev 4 RTL"; \
	rm -rf generated framework; \
	mv JTCore.scala chisel/src/; cp -R $(target)/framework $(target)/build.mill .; \
	./framework/mill --no-server root.runMain platform.handheld.HandheldTop JTCore 4 \
	    --target-dir=$(work)/generated >mill.log 2>&1 || { tail -30 mill.log; exit 1; }; \
	touch generated/.complete

rtl:
	@mkdir -p $(work)
	@set -e; cd $(work); \
	if test -f "$(CORES)/$(SYSNAME)/cfg/mem.yaml"; then jtframe mem $(SYSNAME) $(flags) --local --nodbg; fi; \
	jtframe mmr $(SYSNAME); jtframe files syn $(SYSNAME) $(flags) --local

# Use explicit output enables for two-state Verilator on bidirectional pads.
simulate: check rtl chisel
	@set -e; cd $(work)/rtl; \
	verilator --timing -UVERILATOR -DJTFRAME_SIM_DQ_OE --timescale 1ns/1ps --relative-includes \
	    -I. -Imodules/jtframe/hdl/inc -Icores/$(SYSNAME)/hdl \
	    --top-module gamebub_test --Mdir ../obj --no-assert-case \
	    -Wno-BLKANDNBLK -Wno-fatal -Wno-TIMESCALEMOD -Wno-PINMISSING \
	    $(if $(filter 1,$(LINT)),--lint-only,--binary -j 4 -O3 -MAKEFLAGS OPT_FAST=-O3) $(trace) $(SIMULATOR_EXTRA) \
	    $(ver)/{xilinx,host,gamebub_test,w9825g6kh,is61wv25616}.sv \
	    $(JTFRAME)/hdl/ver/mt48lc16m16a2.v $(target)/framework/verilog/handheld/pll_reset_generator.sv \
	    $$(sed '/^SpiReceiverFifo.sv$$/d;s|^|../generated/|' ../generated/filelist.f) $$(find . -name '*.sv' | sort) \
	    $(ver)/inputs.cpp $(JTFRAME)/verilator/{cabinet,sim_utils}.cpp -CFLAGS '-I$(JTFRAME)/verilator' \
	    >../build.log 2>&1 || { grep -A3 '^%Error' ../build.log; tail -20 ../build.log; exit 1; }
ifneq ($(LINT),1)
	@set -eo pipefail; cd $(work)/rtl; \
	dips=$${JTFRAME_SIM_DIPS#0x}; \
	if [[ -n $$dips ]]; then dips=ffffffff$$dips; dips=+dips=$${dips: -8}; fi; \
	$(if $(VIDEO_DUMP),mkdir -p ../../../frames;) \
	../obj/Vgamebub_test +rom="$(CURDIR)/rom.bin" $(if $(ram),+ram="$(abspath $(ram))") $$dips \
	    $(if $(CABINET_INPUTS),+cab="$(CABINET_INPUTS)") +ms=$(SIM_MS) $(if $(VIDEO_DUMP),+video) \
	    $(if $(trace),+trace=$(or $(DUMP_START),0)) \
	    $(if $(MAXFRAME),+frames=$(MAXFRAME)) | tee ../simulation.log; \
	grep -q '^PASS Game Bub' ../simulation.log
endif

.PHONY: sdram memory
# Test both pll7159 modes and the two integer Hz values around 15 ns.
# Keep HF fixed across the threshold so only JTFRAME_MCLK determines waits.
sdram:
	@mkdir -p $(work)
	@set -eo pipefail; cd $(work); \
	for clock in 0:57291667 1:114583333 1:66666666 1:66666667; do \
	    fast=$${clock%:*}; hz=$${clock#*:}; \
	    for ap in 0 1; do for bl0 in 2 4; do for bl1 in 2 4; do \
	        iverilog -g2012 -DJTFRAME_SIM_DQ_OE -DJTFRAME_MCLK=$$hz -s sdram_tb -Psdram_tb.HF=$$fast \
	            -Psdram_tb.BL0=$$bl0 -Psdram_tb.BL1=$$bl1 \
	            -Psdram_tb.AW=$$((22+fast)) -Psdram_tb.AP=$$ap -Psdram_tb.ACCESS=$$((3+3*ap)) \
	            -o sdram.vvp $(ver)/{sdram_tb,w9825g6kh}.sv $(target)/hdl/jtframe_gamebub_sdram.sv \
	            $(JTFRAME)/hdl/ver/mt48lc16m16a2.v; \
	        vvp sdram.vvp | tee sdram.log; grep -q '^PASS Game Bub' sdram.log; \
	    done; done; done; \
	done

memory: sdram
	@mkdir -p $(work)
	@set -eo pipefail; cd $(work); \
	for ac in 3.0 6.0; do \
	    iverilog -g2012 -DJTFRAME_SIM_DQ_OE -s memory_tb -Pmemory_tb.ACCESS=$$ac -o memory.vvp \
	        $(ver)/{memory_tb,w9825g6kh,is61wv25616}.sv $(JTFRAME)/hdl/ver/mt48lc16m16a2.v; \
	    vvp memory.vvp | tee memory.log; grep -q '^PASS Game Bub' memory.log; \
	done
