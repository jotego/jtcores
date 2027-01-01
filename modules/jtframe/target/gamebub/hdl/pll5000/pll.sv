// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL5000. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(24.0),
    .DIV48(30), .DIV_LCD(40), .DIV_SPI(7)
) u_clocks (.*);
endmodule
