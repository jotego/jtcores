// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6000. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
`ifdef JTFRAME_SDRAM96
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(21.125),
    .DIV48(22), .DIV_LCD(36), .DIV_SPI(6), .SDRAM_PHASE(130.909)
`else
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(24.0),
    .DIV48(25), .DIV_LCD(40), .DIV_SPI(7)
`endif
) u_clocks (.*);
endmodule
