# SPDX-License-Identifier: GPL-3.0-or-later
# The C-chip MCU advances on i_MCUCLK_PCEN or a subset of its pulses.
# Leave the host interface, shared memory and soft-stop timer clears at
# full speed. The microcode ROM samples only on mcrom_read_tick.
set ika87ad [get_cells -hierarchical -filter {REF_NAME == IKA87AD || ORIG_REF_NAME == IKA87AD}]
set ika87ad_path [get_property NAME $ika87ad]
set ika87ad_regs [get_cells -hierarchical -filter "IS_SEQUENTIAL && NAME =~ $ika87ad_path/* && \
    NAME !~ */timer0_reg* && NAME !~ */timer1_reg*"]
set_multicycle_path 2 -setup -from $ika87ad_regs -to $ika87ad_regs
set_multicycle_path 1 -hold  -from $ika87ad_regs -to $ika87ad_regs
