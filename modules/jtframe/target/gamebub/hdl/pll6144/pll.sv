// SPDX-License-Identifier: GPL-3.0-or-later
// Game Bub, JTFRAME_PLL6144. The 50 MHz reference feeds one MMCM.
module pll (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
jtframe_gamebub_mmcm #(
    .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(21.625),
    .DIV48(22), .DIV_LCD(36), .DIV_SPI(6)
) u_clocks (.*);
endmodule
