# SPDX-License-Identifier: GPL-3.0-or-later
# Each integration has one JT8051. Its cen pulses are separated by at least
# one idle clock (checked in jt8051.v). Keep the wrapper, reset counters,
# PROM programming port and rom_addr on single-cycle timing.
set jt8051_cpu [get_cells -hierarchical -filter {REF_NAME == jt8051 || ORIG_REF_NAME == jt8051}]
set jt8051_top [get_property NAME $jt8051_cpu]
set jt8051_parent [get_property PARENT $jt8051_cpu]
set jt8051_regs [get_cells -hierarchical -filter "IS_SEQUENTIAL && NAME =~ $jt8051_top/*"]
set_multicycle_path 2 -setup -from $jt8051_regs -to $jt8051_regs
set_multicycle_path 1 -hold  -from $jt8051_regs -to $jt8051_regs

# u_ramu has CEN_RD=1. The write-through data path to q_m is selected
# only on an enabled write. Exclude the free-running RAM clear circuit.
set jt8051_ram [get_cells -hierarchical -filter "IS_SEQUENTIAL && NAME =~ $jt8051_parent/u_ramu/u_ramu/*"]
set_multicycle_path 2 -setup -from $jt8051_regs -to $jt8051_ram
set_multicycle_path 1 -hold  -from $jt8051_regs -to $jt8051_ram
set jt8051_q [filter $jt8051_ram {NAME =~ */q_m_reg* || REF_NAME =~ RAMB*}]
set_multicycle_path 2 -setup -from $jt8051_q -to $jt8051_regs
set_multicycle_path 1 -hold  -from $jt8051_q -to $jt8051_regs

# Only the enabled read port drives the CPU. Sys1 uses rom_l instead.
# The intervening rom_addr register samples every clock.
set jt8051_rom [get_cells -hierarchical -filter "IS_SEQUENTIAL && \
    (NAME =~ $jt8051_parent/u_prom/mem_reg* || NAME =~ $jt8051_parent/u_prom/qq1_reg* || \
     NAME =~ $jt8051_parent/rom_l_reg*)"]
set_multicycle_path 2 -setup -from $jt8051_rom -to $jt8051_regs
set_multicycle_path 1 -hold  -from $jt8051_rom -to $jt8051_regs
