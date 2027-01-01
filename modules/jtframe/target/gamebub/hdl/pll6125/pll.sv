// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6125. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
    .DIVCLK_DIVIDE(4), .CLKFBOUT_MULT_F(54.875),
    .DIV48(14), .DIV_LCD(23), .DIV_SPI(4)
) u_clocks (.*);
endmodule
