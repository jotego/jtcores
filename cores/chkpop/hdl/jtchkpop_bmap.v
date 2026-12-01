/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_bmap(
    input                rst, clk, pxl_cen, start,
    input        [ 7:0]  x, next_y,
    input                line, flipx, flipy,
    output       [14:2]  ram_addr,
    output reg           ram_cs,
    input        [31:0]  ram_data,
    input                ram_ok,
    output reg   [ 3:0]  pxl
);

reg  [ 7:0] sy;
reg  [ 4:0] col;
reg         wr_line, gap, fx, flip_read;
wire [31:0] grp;
wire [ 2:0] bitpos = x[2:0] ^ {3{!flip_read}};

assign ram_addr = {sy,col ^ {5{!fx}}};

always @(posedge clk) begin
    if( rst ) begin
        ram_cs    <= 0;
        gap       <= 0;
        col       <= 0;
        fx        <= 0;
        flip_read <= 0;
    end else begin
        if( start && !ram_cs && !gap ) begin
            sy        <= next_y ^ {8{!flipy}};
            fx        <= flipx;
            flip_read <= fx;
            wr_line   <= next_y[0];
            col       <= 0;
            ram_cs    <= 1;
        end
        if( ram_cs && ram_ok ) begin
            ram_cs <= 0;
            col    <= col+1'd1;
            gap    <= !(&col);
        end
        if( gap ) begin
            gap    <= 0;
            ram_cs <= 1;
        end
    end
    if( pxl_cen ) pxl <= {grp[{2'b00,bitpos}],grp[{2'b10,bitpos}],grp[{2'b01,bitpos}],grp[{2'b11,bitpos}]};
end

jtframe_dual_ram #(
    .AW ( 6  ),
    .DW ( 32 )
) u_line(
    .clk0  ( clk              ),
    .data0 ( ram_data         ),
    .addr0 ( {wr_line,col}    ),
    .we0   ( ram_cs && ram_ok ),
    .q0    (                  ),
    .clk1  ( clk              ),
    .data1 ( 32'd0            ),
    .addr1 ( {line,x[7:3]}    ),
    .we1   ( 1'b0             ),
    .q1    ( grp              )
);

endmodule
