# SPDX-License-Identifier: GPL-3.0-or-later
# Rev 4 IS61WV25616BLL-10. Both display clocks have >32 ns periods.
# WE launches half a clock after A/DQ and ends half a clock before
# release. Budget both output data and tristate. LB/UB are constant.
# Read in one clock: 11 out + 10 tAA + 1 board + 9 in = 31 ns,
# leaving >1 ns for clock skew. PCB allowance is 0.5 ns each way.
set_max_delay 11.0 -datapath_only -from [get_clocks *] -to [get_ports {sram_a[*] sram_io[*] sram_we_n sram_oe_n sram_ce_n}]
set_max_delay 9.0 -datapath_only -from [get_ports {sram_io[*]}]
