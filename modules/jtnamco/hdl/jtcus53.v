/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// Namco 53XX: MB8843 running the 53xx.bin mask ROM (input multiplexer). See README.md

module jtcus53(
    input             rst,      // active high, from a register (Pole Position: IOSEL low)
    input             clk,
    input             cen,      // MCU oscillator clock (EX), six per machine cycle
    // MCU program
    output     [ 9:0] rom_addr,
    input      [ 7:0] rom_data,
    // 06XX side
    input             irq_n,    // /IO line of the 06XX
    output     [ 7:0] dout,     // O port, ID bus
    // inputs and outputs
    input      [ 3:0] kin,      // K3-K1: mode (0 on Pole Position)
    input      [15:0] rin,      // R0-R15: input ports 0-3
    output     [ 3:0] pout      // P port: CS0-CS3 to external multiplexers
);

jtmb88 u_mcu(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .k_in       ( kin       ),
    .o_out      ( dout      ),
    .p_out      ( pout      ),
    .r_in       ( rin       ),
    .r_out      (           ),
    .o_we       (           ),
    .p_we       (           ),
    .r_we       (           ),
    .irq_n      ( irq_n     ),
    .tc_n       ( 1'b1      ),
    .sc_n       ( 1'b1      ),
    .si         ( 1'b0      ),
    .so         (           )
);

endmodule
