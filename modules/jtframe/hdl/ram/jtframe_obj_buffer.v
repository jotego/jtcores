/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 27-10-2017 */

module jtframe_obj_buffer #(parameter
    DW          = 8,
    AW          = 9,
    ALPHAW      = 4,
    ALPHA       = 32'HF,
    BLANK       = ALPHA,
    BLANK_DLY   = 2,
    FLIP_OFFSET = 0,
    SW          = 1,
    SHADOW_PEN  = ALPHA,
    SHADOW      = 0,
    KEEP_OLD    = 0,
    LATCH_RD    = 1
)(
    input   clk,
    input   LHBL,
    input   flip,
    input   [DW-1:0] wr_data,
    input   [AW-1:0] wr_addr,
    input   we,
    input   [AW-1:0] rd_addr,
    input   rd,
    output  [DW-1:0] rd_data
);

jtframe_obj_buffer_rd #(
    .DW         ( DW          ),
    .AW         ( AW          ),
    .ALPHAW     ( ALPHAW      ),
    .ALPHA      ( ALPHA       ),
    .BLANK      ( BLANK       ),
    .BLANK_DLY  ( BLANK_DLY   ),
    .FLIP_OFFSET( FLIP_OFFSET ),
    .SW         ( SW          ),
    .SHADOW_PEN ( SHADOW_PEN  ),
    .SHADOW     ( SHADOW      ),
    .KEEP_OLD   ( KEEP_OLD    ),
    .LATCH_RD   ( LATCH_RD    )
) u_buffer(
    .clk        ( clk         ),
    .LHBL       ( LHBL        ),
    .flip       ( flip        ),
    .wr_data    ( wr_data     ),
    .wr_addr    ( wr_addr     ),
    .we         ( we          ),
    .rd_addr    ( rd_addr     ),
    .rd         ( rd          ),
    .rd_data    ( rd_data     ),
    .wr_old     (             )
);

endmodule
