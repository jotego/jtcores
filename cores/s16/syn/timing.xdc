# SPDX-License-Identifier: GPL-3.0-or-later
# The phase, envelope and operator pipelines share cen_p1. The register
# interface and the logic producing enables still have one clock.
set jt51_pipe [get_cells -hierarchical -filter {IS_SEQUENTIAL && \
    (NAME =~ */u_jt51/u_pg/* || NAME =~ */u_jt51/u_eg/* || NAME =~ */u_jt51/u_op/*)}]
set_multicycle_path 2 -setup -from $jt51_pipe -to $jt51_pipe
set_multicycle_path 1 -hold  -from $jt51_pipe -to $jt51_pipe
