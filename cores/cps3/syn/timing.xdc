# SPDX-License-Identifier: GPL-3.0-or-later
# The header registers are loaded while the game is held in reset.
# The Quartus data_io QSCK receiver does not exist on Game Bub.
set cps3_static [get_cells -hierarchical -filter {IS_SEQUENTIAL && \
    (NAME =~ */u_keyload/cps3_key1_reg* || NAME =~ */u_keyload/cps3_key2_reg*)}]
set_false_path -from $cps3_static
