// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6293. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(18.125),
    .DIV48(18), .DIV_LCD(30), .DIV_SPI(5)
) u_clocks (.*);
endmodule
