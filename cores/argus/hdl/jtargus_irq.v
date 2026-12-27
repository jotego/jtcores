/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_irq(
    input        rst, clk,
    input        irq_a, vec4,
    input        m1_n, iorq_n,
    output       int_n, ack,
    output [7:0] vector
);

wire [1:0] pending;

assign ack    = !m1_n && !iorq_n;
assign int_n  = ~|pending;
assign vector = {3'b110, vec4, ~vec4, 3'b111};

jtframe_edge u_irq_a(
    .rst    ( rst        ),
    .clk    ( clk        ),
    .edgeof ( irq_a      ),
    .clr    ( ack        ),
    .q      ( pending[0] )
);

jtframe_edge u_vec4(
    .rst    ( rst        ),
    .clk    ( clk        ),
    .edgeof ( vec4       ),
    .clr    ( ack        ),
    .q      ( pending[1] )
);

endmodule
