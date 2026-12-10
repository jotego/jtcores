# jtframe_rsthold

All game resets, including `rst96`, stay asserted while the SDRAM RAM slots
erase their contents, and are released at most two clock cycles after the
erase ends. A clock domain that left reset early would use the SDRAM during
the erase and change its length from run to run.
