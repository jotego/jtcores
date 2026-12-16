/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 11-12-2026 */

module jtframe_dualwr_ram16 #(parameter AW=10,
    SIMFILE="",
    SIMHEXFILE_LO="", SIMHEXFILE_HI="",
    ENDIAN=0
)(
    input         clk0,
    input  [15:0] data0,
    input  [AW:1] addr0,
    input  [ 1:0] we0,
    input         clk1,
    input  [15:0] data1,
    input  [AW:1] addr1,
    input  [ 1:0] we1,
    output [15:0] q1
);

jtframe_dual_ram16 #(
    .AW             ( AW            ),
    .SIMFILE        ( SIMFILE       ),
    .SIMHEXFILE_LO  ( SIMHEXFILE_LO ),
    .SIMHEXFILE_HI  ( SIMHEXFILE_HI ),
    .ENDIAN         ( ENDIAN        )
) u_ram(
    .clk0           ( clk0          ),
    .data0          ( data0         ),
    .addr0          ( addr0         ),
    .we0            ( we0           ),
    .q0             (               ),
    .clk1           ( clk1          ),
    .data1          ( data1         ),
    .addr1          ( addr1         ),
    .we1            ( we1           ),
    .q1             ( q1            )
);

endmodule
