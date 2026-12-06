/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Sound customs (sheet 9A): 52XX 9E speech and 54XX 9FA noise. See doc/sound.md

module jtpole_sndcus(
    input             rst,
    input             clk,
    input             pxl_cen,      // 6.144 MHz
    input      [ 8:0] hdump,        // hdump[0] = 1H
    input             iosel,        // low resets the 52XX and 54XX
    // 06XX
    input      [ 7:0] n06_dout,
    input      [ 1:0] n06_cs,       // bit 0 52XX, bit 1 54XX
    input      [ 1:0] n06_wr,
    // 52XX speech ROMs
    output     [14:0] pcm_addr,
    output            pcm_cs,
    input             pcm_ok,       // checked in simulation only
    input      [ 7:0] pcm_data,
    // MCU programs
    output     [ 9:0] mcu52_addr,
    input      [ 7:0] mcu52_data,
    output     [ 9:0] mcu54_addr,
    input      [ 7:0] mcu54_data,
    // DAC inputs
    output     [ 3:0] snd52,        // CHANL4
    output     [ 3:0] snd54_0,      // CHANL3 (O0-O3, sheet 9A)
    output     [ 3:0] snd54_1,      // CHANL2 (O4-O7)
    output     [ 3:0] snd54_2,      // CHANL1 (R4-R7)
    // write strobes, for tests
    output            snd52_we,
    output            snd54_owe,
    output            snd54_rwe
);

wire [15:0] addr52;
wire [ 7:0] data52;
wire        mcu_cen, irq52_n, irq54_n;
reg         mcu_rst;

assign mcu_cen  = pxl_cen && hdump[1:0]==2'b00;
assign irq52_n  = ~n06_cs[0];
assign irq54_n  = ~n06_cs[1];
assign pcm_addr = addr52[14:0];
assign pcm_cs   = 1;
assign data52   = addr52[15] ? 8'hff : pcm_data;

always @(posedge clk) mcu_rst <= rst | ~iosel;

`ifdef SIMULATION
// The 52XX reads the ROM two machine cycles after the last address write
// (52xx.bin 07D-07F). Check that the data is there after one machine cycle
reg [15:0] addr_l;
reg [ 2:0] mc_cnt;
always @(posedge clk) begin
    addr_l <= addr52;
    if( addr52 != addr_l ) mc_cnt <= 0;
    else if( mcu_cen && mc_cnt!=7 ) mc_cnt <= mc_cnt + 3'd1;
    if( mc_cnt==6 && !pcm_ok && !mcu_rst ) begin
        $display("ERROR: jtpole_sndcus: the speech ROM took more than one MCU machine cycle (%m)");
        $finish;
    end
end
`endif

jtcus52 u_52(
    .rst        ( mcu_rst   ),
    .clk        ( clk       ),
    .cen        ( mcu_cen   ),
    .rom_addr   ( mcu52_addr),
    .rom_data   ( mcu52_data),
    .irq_n      ( irq52_n   ),
    .wr         ( n06_wr[0] ),
    .din        ( n06_dout  ),
    .pcm_addr   ( addr52    ),
    .pcm_data   ( data52    ),
    .si         ( 1'b1      ),
    .tc_n       ( 1'b0      ),
    .snd        ( snd52     ),
    .snd_we     ( snd52_we  )
);

jtcus54 u_54(
    .rst        ( mcu_rst   ),
    .clk        ( clk       ),
    .cen        ( mcu_cen   ),
    .rom_addr   ( mcu54_addr),
    .rom_data   ( mcu54_data),
    .irq_n      ( irq54_n   ),
    .wr         ( n06_wr[1] ),
    .din        ( n06_dout  ),
    .out0       ( snd54_0   ),
    .out1       ( snd54_1   ),
    .out2       ( snd54_2   ),
    .o_we       ( snd54_owe ),
    .r_we       ( snd54_rwe )
);

endmodule
