/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Namco 51XX: MB8843 running the 51xx.bin mask ROM (coins, credits, inputs). See README.md

module jtcus51(
    input             rst,      // active high, from a register (Pole Position: IOSEL low)
    input             clk,
    input             cen,      // MCU oscillator clock (EX), six per machine cycle
    // MCU program
    output     [ 9:0] rom_addr,
    input      [ 7:0] rom_data,
    // 06XX side
    input             irq_n,    // /IO line of the 06XX
    input             rw,       // 06XX R/W pin
    input             wr,       // 06XX write strobe
    input      [ 7:0] din,
    output reg [ 7:0] dout,     // ID bus
    // inputs and outputs
    input      [15:0] rin,      // R0-R15 pins
    input             tc_n,     // /TC pin: /VBLANK on Pole Position (falls when the blanking starts)
    output     [ 3:0] pout      // P port: coin counters, lamps
);

wire [ 7:0] o_out;
wire [ 3:0] k_in;
wire        o_we;

assign k_in = { rw, dout[2:0] };

always @(posedge clk) begin
    if( rst ) begin
        dout <= 8'hff;
    end else begin
        if( o_we ) dout <= o_out;
        if( wr   ) dout <= din;
    end
end

jtmb88 u_mcu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( k_in      ),
    .o_out      ( o_out     ),
    .p_out      ( pout      ),
    .r_in       ( rin       ),
    .r_out      (           ),
    .o_we       ( o_we      ),
    .p_we       (           ),
    .r_we       (           ),
    .irq_n      ( irq_n     ),
    .tc_n       ( tc_n      ),
    .sc_n       ( 1'b1      ),
    .si         ( 1'b0      ),
    .so         (           )
);

endmodule
