// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6048. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
    .DIVCLK_DIVIDE(3), .CLKFBOUT_MULT_F(52.25),
    .DIV48(18), .DIV_LCD(29), .DIV_SPI(5)
) u_clocks (.*);
endmodule
