// SPDX-License-Identifier: GPL-3.0-or-later
// Rev 4. All clock outputs come from the same 50 MHz reference.
module jtframe_gamebub_pll (
    input  wire clocks_clockIn50M,
    output wire clocks_clockOutSystem, clocks_clockOutDisplay, clocks_clockOutSpi,
`ifdef JTFRAME_SDRAM96
    output wire clk48,
`endif
    output wire clocks_locked, clk24, clk96, sdram_clock
);
wire feedback, sys, display, spi, aux24, aux96, dram;

MMCME2_BASE #(
    .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(1),
`ifdef JTFRAME_SDRAM96
    // 1056.25 MHz VCO, system 96.023 MHz, pixels 8.002 MHz.
    .CLKFBOUT_MULT_F(21.125),
    .CLKOUT0_DIVIDE_F(22.0), .CLKOUT1_DIVIDE(11), .CLKOUT2_DIVIDE(36),
    .CLKOUT3_DIVIDE(6), .CLKOUT4_DIVIDE(44), .CLKOUT5_DIVIDE(11),
`elsif JTFRAME_PLL6293
    // 1006.25 MHz VCO, 50.3125 MHz system, 6.2890625 MHz pixels.
    .CLKFBOUT_MULT_F(20.125),
    .CLKOUT0_DIVIDE_F(10.0), .CLKOUT1_DIVIDE(20), .CLKOUT2_DIVIDE(34),
    .CLKOUT3_DIVIDE(6), .CLKOUT4_DIVIDE(40), .CLKOUT5_DIVIDE(20),
`else
    .CLKFBOUT_MULT_F(24.0),
    .CLKOUT0_DIVIDE_F(12.5), .CLKOUT1_DIVIDE(25), .CLKOUT2_DIVIDE(40),
    // 171.43 MHz gives the SPI FIFO setup margin above the 160 MHz minimum.
    .CLKOUT3_DIVIDE(7), .CLKOUT4_DIVIDE(50), .CLKOUT5_DIVIDE(25),
`endif
`ifdef JTFRAME_SDRAM96
    .CLKOUT5_PHASE(130.909)
`else
    .CLKOUT5_PHASE(135.0)
`endif
) u_mmcm (
    .CLKIN1(clocks_clockIn50M), .CLKFBIN(feedback), .CLKFBOUT(feedback),
    .RST(1'b0), .PWRDWN(1'b0), .LOCKED(clocks_locked),
    .CLKOUT0(aux96), .CLKOUT1(sys), .CLKOUT2(display), .CLKOUT3(spi),
    .CLKOUT4(aux24), .CLKOUT5(dram)
);
BUFG u_sys     (.I(sys),     .O(clocks_clockOutSystem));
BUFG u_display (.I(display), .O(clocks_clockOutDisplay));
BUFG u_spi     (.I(spi),     .O(clocks_clockOutSpi));
BUFG u_clk24   (.I(aux24),   .O(clk24));
`ifdef JTFRAME_SDRAM96
assign clk96 = clocks_clockOutSystem;
BUFG u_clk48   (.I(aux96),   .O(clk48));
`else
BUFG u_clk96   (.I(aux96),   .O(clk96));
`endif
BUFG u_dram    (.I(dram),    .O(sdram_clock));
endmodule
