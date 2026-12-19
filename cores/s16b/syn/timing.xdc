# SPDX-License-Identifier: GPL-3.0-or-later
# The ROM header selects either the MCU or an FD CPU on System 16B.
# The MCU bus cycle reaches the decoders from the mapper, after u_sync.
# Only wredge_mcu can request the bus. Keep the CPU address path timed.
set s16b_mcu [get_cells -hierarchical -filter {IS_SEQUENTIAL && \
    (NAME =~ */u_main/u_mapper/mcu_amux_reg* || NAME =~ */u_main/u_mapper/mcu_asn_reg* || \
     NAME =~ */u_main/u_mapper/bus_mcu_reg*)}]
set s16b_dec [get_cells -hierarchical -filter {IS_SEQUENTIAL && \
    (NAME =~ */u_main/u_dec1094/* || NAME =~ */u_main/u_dec1089/*)}]
set_false_path -from $s16b_mcu -to $s16b_dec

# JT7759's ADPCM state changes only on cen_dec. The divider counters
# change on cen. Keep paths between the two groups, the pulse generators
# and the external bus handshakes single-cycle.
set jt7759_dec [get_cells -hierarchical -filter {IS_SEQUENTIAL && NAME =~ */u_pcm/u_adpcm/*}]
set jt7759_div [get_cells -hierarchical -filter {IS_SEQUENTIAL && \
    (NAME =~ */u_pcm/u_div/cnt4_reg* || NAME =~ */u_pcm/u_div/decdiv_reg* || \
     NAME =~ */u_pcm/u_div/divby_l_reg*)}]
set_multicycle_path 2 -setup -from $jt7759_dec -to $jt7759_dec
set_multicycle_path 1 -hold  -from $jt7759_dec -to $jt7759_dec
set_multicycle_path 2 -setup -from $jt7759_div -to $jt7759_div
set_multicycle_path 1 -hold  -from $jt7759_div -to $jt7759_div
