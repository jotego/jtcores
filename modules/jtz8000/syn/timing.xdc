# SPDX-License-Identifier: GPL-3.0-or-later
# Pole Position has two CPUs with independent step enables. Neither CPU
# can take consecutive steps. Never relax a path between the two CPUs.
# Select the step registers by block so the free-running ready register
# and the external microcode ROM stay out. The bus WAIT counter can run
# while a CPU is frozen. uword launches on step but must load in one clock.
set z8_step [get_cells -hierarchical -regexp -filter {IS_SEQUENTIAL && \
    NAME =~ ".*/u_dual/u_core[01]/.*" && \
    (NAME =~ ".*/u_core[01]/(nvi_dly|int_req)_reg.*" || \
     NAME =~ ".*/u_regs/.*" || \
     NAME =~ ".*/u_ctrl/(uword|nz_r|bz_r|dv_r|uaddr|jsr_ret|ir|halted|cnt|rpt_ua|rstack)_reg.*" || \
     NAME =~ ".*/u_bus/(busy|bstep|kind|addr_l|dout_l|bw_l|st_l|ns_l|md)_reg.*")}]
set z8_src0 [filter $z8_step {NAME =~ */u_dual/u_core0/*}]
set z8_src1 [filter $z8_step {NAME =~ */u_dual/u_core1/*}]
set z8_dst0 [filter $z8_src0 {NAME !~ */uword*}]
set z8_dst1 [filter $z8_src1 {NAME !~ */uword*}]
set_multicycle_path 2 -setup -from $z8_src0 -to $z8_dst0
set_multicycle_path 1 -hold  -from $z8_src0 -to $z8_dst0
set_multicycle_path 2 -setup -from $z8_src1 -to $z8_dst1
set_multicycle_path 1 -hold  -from $z8_src1 -to $z8_dst1
