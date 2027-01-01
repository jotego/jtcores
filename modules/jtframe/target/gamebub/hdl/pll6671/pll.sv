// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6671. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
`ifdef JTFRAME_SDRAM96
    .DIVCLK_DIVIDE(3), .CLKFBOUT_MULT_F(51.25),
    .DIV48(16), .DIV_LCD(28), .DIV_SPI(5)
`else
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(13.875),
    .DIV48(13), .DIV_LCD(23), .DIV_SPI(4)
`endif
) u_clocks (.*);
endmodule
