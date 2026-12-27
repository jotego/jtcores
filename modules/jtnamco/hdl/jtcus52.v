/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Namco 52XX: MB8843 running the 52xx.bin mask ROM (sample player). See README.md

module jtcus52(
    input             rst,      // active high, from a register (Pole Position: IOSEL low)
    input             clk,
    input             cen,      // MCU oscillator clock (EX), six per machine cycle
    // MCU program
    output     [ 9:0] rom_addr,
    input      [ 7:0] rom_data,
    // 06XX side
    input             irq_n,    // /IO line of the 06XX
    input             wr,       // 06XX write strobe
    input      [ 7:0] din,
    // sample ROMs
    output     [15:0] pcm_addr,
    input      [ 7:0] pcm_data,
    input             si,
    input             tc_n,
    // DAC
    output     [ 3:0] snd,
    output            snd_we    // one-clk strobe on each P port write
);

reg  [ 3:0] cmd;
wire [15:0] r_out;
wire [ 7:0] o_out;
wire [15:0] r_in;

assign pcm_addr = { o_out, r_out[15:8] };
assign r_in     = { 8'd0, pcm_data };

always @(posedge clk) begin
    if( rst ) begin
        cmd <= 0;
    end else if( wr ) begin
        cmd <= din[3:0];
    end
end

jtmb88 u_mcu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( cmd       ),
    .o_out      ( o_out     ),
    .p_out      ( snd       ),
    .r_in       ( r_in      ),
    .r_out      ( r_out     ),
    .o_we       (           ),
    .p_we       ( snd_we    ),
    .r_we       (           ),
    .irq_n      ( irq_n     ),
    .tc_n       ( tc_n      ),
    .sc_n       ( 1'b1      ),
    .si         ( si        ),
    .so         (           )
);

endmodule
