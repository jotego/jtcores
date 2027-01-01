// SPDX-License-Identifier: GPL-3.0-or-later
// Reuse the primitive stubs in host_tb.sv. Check parameters, not waveforms.
module pll_tb;
pll dut (.refclk(1'b0));
`define MMCM dut.u_clocks.u_mmcm
real vco, sys, aux, base, lcd, spi;
initial begin
    vco = 1.0e9 / `MMCM.CLKIN1_PERIOD * `MMCM.CLKFBOUT_MULT_F / `MMCM.DIVCLK_DIVIDE;
    sys = vco / `MMCM.CLKOUT1_DIVIDE;
    aux = vco / `MMCM.CLKOUT0_DIVIDE_F;
    lcd = vco / `MMCM.CLKOUT2_DIVIDE;
    spi = vco / `MMCM.CLKOUT3_DIVIDE;
    base = 2.0 * vco / `MMCM.CLKOUT4_DIVIDE;
`ifdef JTFRAME_SDRAM96
    if (sys != 2.0*base || aux != base) $fatal(1, "fast clock ratios");
`else
    if (sys != base || aux != 2.0*base) $fatal(1, "normal clock ratios");
`endif
    if (`MMCM.CLKIN1_PERIOD != 20.0 || vco < 600e6 || vco > 1200e6) $fatal(1, "MMCM VCO");
    if (`MMCM.CLKOUT5_DIVIDE != `MMCM.CLKOUT1_DIVIDE) $fatal(1, "SDRAM divider");
    if (lcd < 25.8e6 || lcd > 35e6 || spi <= 160e6) $fatal(1, "display or SPI range");
    if ($rtoi(sys+0.5) != `JTFRAME_MCLK || $rtoi(lcd+0.5) != `GAMEBUB_DISPLAY_HZ ||
        $rtoi(spi+0.5) != `GAMEBUB_SPI_HZ) $fatal(1, "clock mismatch: %f %f %f", sys, lcd, spi);
    $finish;
end
`undef MMCM
endmodule
