# SPDX-License-Identifier: GPL-3.0-or-later
# Rev 4 IS61WV25616BLL-10. No SRAM clock. Budget each leg separately
# from the launching register to the pad and from DQ to the line RAM.
# Allow 0.5 ns per PCB leg and 0.75 ns for clock skew and uncertainty.
# Minimum phase is 8.727 ns fast, 17.454 ns normal. Keep the one-phase
# limit on address, controls and DQ release. LB and UB are constant.
set_max_delay 7.25 -datapath_only -from [get_clocks *] -to [get_ports {sram_a[*] sram_io[*] sram_we_n sram_ce_n}]

# SETUP to WE falling is two fast clocks or one normal clock. Require
# data at the chip by then: 17.454 - 0.5 PCB - 0.75 skew > 16 ns.
# WE stays low for at least another 3 fast or 2 normal clocks (tSD=6 ns).
# Only override the data input of the output buffers, never their T pins.
# Vivado inserts these buffers after elaboration.
set sram_dq [get_ports {sram_io[*]}]
set sram_bufs [get_cells -quiet -of_objects [get_nets -of_objects $sram_dq] -filter {REF_NAME == OBUFT || REF_NAME == IOBUF}]
set_max_delay 16.0 -datapath_only -from [get_clocks *] -through [get_pins -of_objects $sram_bufs -filter {REF_PIN_NAME == I}] -to $sram_dq

# Normal mode has one clock from OE to sample, fast has three.
# 5.75 out + 4.5 tDOE + 1 board + 5.4 in + 0.75 skew = 17.4 ns.
# Address gets an extra clock (tAA = 10 ns). OE rises two phases
# before FPGA drive, allowing the chip 4 ns to release the bus.
set_max_delay 5.75 -datapath_only -from [get_clocks *] -to [get_ports sram_oe_n]
set_max_delay 5.4 -datapath_only -from [get_ports {sram_io[*]}]
set_property IOB TRUE [get_ports sram_oe_n]
