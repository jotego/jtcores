# SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
# SPDX-License-Identifier: GPL-3.0-or-later
#
# jtz8000_core only advances on a step: cen, gated by its ready flag, which
# drops for the clock after every step. So two consecutive steps are at least
# two clk apart, and every path between registers that load on a step has two
# clocks (multicycle setup 2, hold 1).
#
# Single-cycle paths stay out:
#  - ready (loads every clock) and the bus lane WAIT counter wcnt (counts on
#    every cen while the core is frozen), as source and destination;
#  - the paths into uword, whose input is the microcode ROM output. uword is a
#    step source like the others: it loads on a step;
#  - everything outside jtz8000_core: the microcode ROM and its address
#    register (the next address must reach it in one clock), jtz8000_cenwrap.
#
# The register names below are checked: if a pattern stops matching (a rename
# in the RTL, or a fitter duplicate that the patterns miss), the guard stops
# with an error instead of relaxing a single-cycle path. ready* and wcnt* also
# catch fitter copies such as ready~DUPLICATE, which stay excluded; the guard
# counts only the original registers (names without "~"), because the fitter
# duplicates them in some designs and not in others. The RTL marks these
# registers.
proc jtz8000_noriginal { col } {
    set n 0
    foreach_in_collection r $col {
        if { [string first "~" [get_object_info -name $r]] < 0 } { incr n }
    }
    return $n
}
set jtz8000_regs  [get_registers -nowarn {jtz8000_core:*|* *|jtz8000_core:*|*}]
set jtz8000_ready [get_registers -nowarn {jtz8000_core:*|ready* *|jtz8000_core:*|ready*}]
set jtz8000_wcnt  [get_registers -nowarn {*|jtz8000_bus:*|wcnt*}]
set jtz8000_uword [get_registers -nowarn {*|jtz8000_ctrl:*|uword*}]
set jtz8000_nregs [get_collection_size $jtz8000_regs]
if { $jtz8000_nregs > 0 } {
    set nready [jtz8000_noriginal $jtz8000_ready]
    set nwcnt  [jtz8000_noriginal $jtz8000_wcnt]
    set nuword [get_collection_size $jtz8000_uword]
    if { $nready < 1 || $nwcnt != 2*$nready || $nuword == 0 } {
        set msg "jtz8000 timing.sdc: unexpected register names (ready $nready, wcnt $nwcnt, uword $nuword). Update the patterns before relaxing any path"
        post_message -type error $msg
        return -code error $msg
    }
    set jtz8000_from [remove_from_collection $jtz8000_regs $jtz8000_ready]
    set jtz8000_from [remove_from_collection $jtz8000_from $jtz8000_wcnt]
    set jtz8000_to   [remove_from_collection $jtz8000_from $jtz8000_uword]
    set_multicycle_path -from $jtz8000_from -to $jtz8000_to -setup -end 2
    set_multicycle_path -from $jtz8000_from -to $jtz8000_to -hold  -end 1
}
