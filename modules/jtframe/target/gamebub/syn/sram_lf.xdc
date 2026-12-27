# SPDX-License-Identifier: GPL-3.0-or-later
# Rev 4 IS61WV25616BLL-10. No SRAM clock. Budget each leg separately
# from the launching register to the pad and from DQ to the line RAM.
# Allow 0.5 ns per PCB leg and 0.75 ns for clock skew and uncertainty.
# Minimum phase is 8.727 ns fast, 17.454 ns normal. A, WE and DQ (both
# data and tristate) must settle within a phase. LB and UB are constant.
set_max_delay 7.25 -datapath_only -from [get_clocks *] -to [get_ports {sram_a[*] sram_io[*] sram_we_n sram_ce_n}]

# Normal mode has one clock from OE to sample, fast has three.
# 5.75 out + 4.5 tDOE + 1 board + 5.4 in + 0.75 skew = 17.4 ns.
# Address gets an extra clock (tAA = 10 ns). OE rises two phases
# before FPGA drive, allowing the chip 4 ns to release the bus.
set_max_delay 5.75 -datapath_only -from [get_clocks *] -to [get_ports sram_oe_n]
set_max_delay 5.4 -datapath_only -from [get_ports {sram_io[*]}]
set_property IOB TRUE [get_ports sram_oe_n]
