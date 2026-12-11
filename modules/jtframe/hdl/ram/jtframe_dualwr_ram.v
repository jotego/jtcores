/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 11-12-2026 */

module jtframe_dualwr_ram #(parameter DW=8, AW=10,
    SIMFILE="", SIMHEXFILE=""
)(
    input           clk0,
    input  [DW-1:0] data0,
    input  [AW-1:0] addr0,
    input           we0,
    input           clk1,
    input  [DW-1:0] data1,
    input  [AW-1:0] addr1,
    input           we1,
    output [DW-1:0] q1
);

jtframe_dual_ram #(
    .DW         ( DW        ),
    .AW         ( AW        ),
    .SIMFILE    ( SIMFILE   ),
    .SIMHEXFILE ( SIMHEXFILE)
) u_ram(
    .clk0       ( clk0      ),
    .data0      ( data0     ),
    .addr0      ( addr0     ),
    .we0        ( we0       ),
    .q0         (           ),
    .clk1       ( clk1      ),
    .data1      ( data1     ),
    .addr1      ( addr1     ),
    .we1        ( we1       ),
    .q1         ( q1        )
);

endmodule
