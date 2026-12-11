# LF buffer write length

This simunit checks how many pixels `jtframe_lfbuf_ddr_ctrl` writes and clears per line, with and without `JTFRAME_LF_OPAQUE`. With the macro, the line is written up to `ln_last`, completing the 128-word burst, and it is not cleared.
