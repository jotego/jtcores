/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Namco 54XX: MB8844 running the 54xx.bin mask ROM (noise generator). See README.md

module jtcus54(
    input             rst,      // active high, from a register (Pole Position: IOSEL low)
    input             clk,
    input             cen,      // MCU oscillator clock (EX), six per machine cycle
    // MCU program
    output     [ 9:0] rom_addr,
    input      [ 7:0] rom_data,
    // 06XX side
    input             irq_n,    // /IO line of the 06XX, R10/IRQ pin
    input             wr,       // 06XX write strobe
    input      [ 7:0] din,
    // DACs
    output     [ 3:0] out0, out1, out2,
    output            o_we,     // one-clk strobe on writes to out0/out1
    output            r_we      // one-clk strobe on writes to out2
);

reg  [ 7:0] cmd;
wire [15:0] r_out, r_in;
wire [ 7:0] o_out;
wire [ 3:0] r_wes, cmd_hi;

assign cmd_hi = cmd[7:4];
assign out0 = o_out[3:0];
assign out1 = o_out[7:4];
assign out2 = r_out[7:4];
assign r_we = r_wes[1];
assign r_in = { 12'd0, cmd[3:0] };

always @(posedge clk) begin
    if( rst ) begin
        cmd <= 0;
    end else if( wr ) begin
        cmd <= din;
    end
end

jtmb88 u_mcu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( cmd_hi    ),
    .o_out      ( o_out     ),
    .p_out      (           ),
    .r_in       ( r_in      ),
    .r_out      ( r_out     ),
    .o_we       ( o_we      ),
    .p_we       (           ),
    .r_we       ( r_wes     ),
    .irq_n      ( irq_n     ),
    .tc_n       ( 1'b1      ),
    .sc_n       ( 1'b1      ),
    .si         ( 1'b0      ),
    .so         (           )
);

endmodule
