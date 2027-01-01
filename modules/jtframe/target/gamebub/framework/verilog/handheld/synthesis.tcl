# Convert fabric clock gates to register enables so data and clock paths
# share the same clock tree, as in the MiSTer synthesis flow.
set_property STEPS.SYNTH_DESIGN.ARGS.GATED_CLOCK_CONVERSION auto [get_runs synth_1]

# Give Vivado the actual routed delays for the final timing optimization.
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
