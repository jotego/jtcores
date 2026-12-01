# SPDX-FileCopyrightText: 2026 Andrea Bogazzi
# SPDX-License-Identifier: GPL-3.0-or-later
# Date: 21-10-2026

# CE and CE_HALF commits are separated by at least three clk cycles.
set_multicycle_path -from {*|v30_core:u_cpu|*} -to {*|v30_core:u_cpu|*} -setup -end 3
set_multicycle_path -from {*|v30_core:u_cpu|*} -to {*|v30_core:u_cpu|*} -hold -end 2
# The external bus keeps its two-cycle cenb sampling allowance.
set_multicycle_path -from {*|v30_core:u_cpu|*} -to {*|jtroundu_v30bus:u_bus|*} -setup -end 2
set_multicycle_path -from {*|v30_core:u_cpu|*} -to {*|jtroundu_v30bus:u_bus|*} -hold -end 2

# These pitch registers share the 4 MHz FM clock enable.
set roundu_fm_pms [get_registers {*|jt51:u_fm|jt51_mmr:u_mmr|jt51_reg:u_reg|jt51_reg_ch:u_csr_ch|pms[*]}]
set roundu_fm_pm [get_registers {*|jt51:u_fm|jt51_lfo:u_lfo|pm[*]}]
set roundu_fm_keycode [get_registers {*|jt51:u_fm|jt51_pg:u_pg|keycode_II[*]}]
if {[get_collection_size $roundu_fm_pms] == 0 || [get_collection_size $roundu_fm_pm] == 0 || [get_collection_size $roundu_fm_keycode] == 0} {
    error "Round Up 5 JT51 pitch timing register collection is empty"
}
set roundu_fm_pitch [add_to_collection $roundu_fm_pms $roundu_fm_pm]
set_multicycle_path -from $roundu_fm_pitch -to $roundu_fm_keycode -setup -end 2
set_multicycle_path -from $roundu_fm_pitch -to $roundu_fm_keycode -hold -end 1
