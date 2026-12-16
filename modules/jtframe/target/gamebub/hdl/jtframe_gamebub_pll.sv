// SPDX-License-Identifier: GPL-3.0-or-later
// Rev 4, pll6000. 50 MHz * 24 = 1200 MHz VCO.
module jtframe_gamebub_pll (
    input  wire clocks_clockIn50M,
    output wire clocks_clockOutSystem, clocks_clockOutDisplay, clocks_clockOutSpi,
    output wire clocks_locked, clk24, clk96, sdram_clock
);
wire feedback, sys, display, spi, aux24, aux96, dram;

MMCME2_BASE #(
    .CLKIN1_PERIOD(20.0), .CLKFBOUT_MULT_F(24.0), .DIVCLK_DIVIDE(1),
    .CLKOUT0_DIVIDE_F(12.5), .CLKOUT1_DIVIDE(25), .CLKOUT2_DIVIDE(40),
    .CLKOUT3_DIVIDE(6), .CLKOUT4_DIVIDE(50), .CLKOUT5_DIVIDE(25),
    .CLKOUT5_PHASE(135.0)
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
BUFG u_clk96   (.I(aux96),   .O(clk96));
BUFG u_dram    (.I(dram),    .O(sdram_clock));
endmodule
