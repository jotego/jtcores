package require ::quartus::project
package require ::quartus::sta
set rev [lindex $quartus(args) 0]
project_open $rev -revision $rev
create_timing_netlist
read_sdc
foreach_in_collection op [get_available_operating_conditions] {
    set_operating_conditions $op
    update_timing_netlist
    set regs [get_registers {*ascal:ascal|*}]
    if {![get_collection_size $regs]} {set regs [get_registers {*ascal|*}]}
    puts "SCALER [get_operating_conditions_info -display_name $op] [get_collection_size $regs]"
    foreach mode {setup hold} {
        report_timing -$mode -from $regs -to $regs -npaths 3 -detail summary -stdout
        report_timing -$mode -npaths 1 -detail summary -stdout
    }
    foreach mode {setup hold} {
        foreach scope {scaler design} {
            if {$scope eq "scaler"} {
                set paths [get_timing_paths -$mode -from $regs -to $regs -npaths 0 -less_than_slack 0 -nworst 1 -detail summary]
            } else {
                set paths [get_timing_paths -$mode -npaths 0 -less_than_slack 0 -nworst 1 -detail summary]
            }
            set sum 0.0
            foreach_in_collection path $paths {
                set sum [expr {$sum + [get_path_info $path -slack]}]
            }
            puts "TNS $scope $mode [get_collection_size $paths] $sum"
        }
    }
}
delete_timing_netlist
project_close
