// SPDX-License-Identifier: GPL-3.0-or-later
// Common clock wiring for the fixed 50 MHz Game Bub PLLs. Only CLKOUT0
// can use a fractional divider. The SDRAM output needs an integer divider.
module jtframe_gamebub_mmcm #(
    parameter integer DIVCLK_DIVIDE = 1,
    parameter real CLKFBOUT_MULT_F = 24.0,
    parameter integer DIV48 = 25, DIV_LCD = 40, DIV_SPI = 7,
    parameter real SDRAM_PHASE = 135.0
) (
    input  wire refclk,
    output wire locked, clk24, clk48, clk96, display, spi, sdram
);
wire feedback, aux, sys, lcd, host, half, dram;
`ifdef JTFRAME_SDRAM96
localparam integer SYS_DIV = DIV48 / 2;
localparam real AUX_DIV = DIV48 * 1.0;
`else
localparam integer SYS_DIV = DIV48;
localparam real AUX_DIV = DIV48 / 2.0;
`endif

MMCME2_BASE #(
    .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(DIVCLK_DIVIDE),
    .CLKFBOUT_MULT_F(CLKFBOUT_MULT_F),
    .CLKOUT0_DIVIDE_F(AUX_DIV), .CLKOUT1_DIVIDE(SYS_DIV),
    .CLKOUT2_DIVIDE(DIV_LCD), .CLKOUT3_DIVIDE(DIV_SPI),
    .CLKOUT4_DIVIDE(2*DIV48), .CLKOUT5_DIVIDE(SYS_DIV),
    .CLKOUT5_PHASE(SDRAM_PHASE)
) u_mmcm (
    .CLKIN1(refclk), .CLKFBIN(feedback), .CLKFBOUT(feedback),
    .RST(1'b0), .PWRDWN(1'b0), .LOCKED(locked),
    .CLKOUT0(aux), .CLKOUT1(sys), .CLKOUT2(lcd), .CLKOUT3(host),
    .CLKOUT4(half), .CLKOUT5(dram)
);
BUFG u_display (.I(lcd),  .O(display));
BUFG u_spi     (.I(host), .O(spi));
BUFG u_clk24   (.I(half), .O(clk24));
`ifdef JTFRAME_SDRAM96
BUFG u_clk48   (.I(aux),  .O(clk48));
BUFG u_clk96   (.I(sys),  .O(clk96));
`else
BUFG u_clk48   (.I(sys),  .O(clk48));
BUFG u_clk96   (.I(aux),  .O(clk96));
`endif
BUFG u_dram    (.I(dram), .O(sdram));
endmodule
