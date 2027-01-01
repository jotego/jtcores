# SPDX-License-Identifier: GPL-3.0-or-later
# jtframe_tms32010 guarantees an idle clock between CLKIN enables. The
# internal RAM reads every clock and the multiplier has a separate enable.
set ika32010 [get_cells -hierarchical -filter {REF_NAME == IKA32010 || ORIG_REF_NAME == IKA32010}]
set ika32010_path [get_property NAME $ika32010]
set ika32010_regs [get_cells -hierarchical -filter "IS_SEQUENTIAL && NAME =~ $ika32010_path/* && \
    NAME !~ */u_ram/* && NAME !~ */u_multiplier/*"]
set_multicycle_path 2 -setup -from $ika32010_regs -to $ika32010_regs
set_multicycle_path 1 -hold  -from $ika32010_regs -to $ika32010_regs
