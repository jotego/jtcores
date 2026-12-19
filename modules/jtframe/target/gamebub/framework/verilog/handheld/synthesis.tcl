# Convert fabric clock gates to register enables so data and clock paths
# share the same clock tree, as in the MiSTer synthesis flow.
set_property STEPS.SYNTH_DESIGN.ARGS.GATED_CLOCK_CONVERSION auto [get_runs synth_1]
