/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_char(
    input                rst, clk, pxl_cen, start,
    input        [ 7:0]  x, next_y,
    input                line,
    input        [ 7:0]  gfxmode,
    input        [ 2:0]  color1, color2,
    output       [ 9:0]  tx_addr,
    input        [ 7:0]  tx_data,
    output reg   [13:1]  rom_addr,
    output               rom_cs,
    input        [15:0]  rom_data,
    input                rom_ok,
    output reg   [ 5:0]  pxl
);

localparam IDLE=2'd0, ADDRESS=2'd1, TILE=2'd2, FETCH=2'd3;
reg  [ 1:0] state;
reg  [ 4:0] col;
reg  [ 7:0] sy;
reg         flipx, flip_read, flip_write, bank1, bank2, wr_line;
reg  [ 2:0] color;
wire [ 8:0] tile = {1'b0,tx_data} + (bank1 && tx_data>=8'hc0 ? 9'h0c0 : 9'd0);
wire [18:0] grp;
wire [ 2:0] bitpos = x[2:0] ^ {3{!flip_read}};

assign tx_addr = {sy[7:3],col ^ {5{flipx}}};
assign rom_cs  = state==FETCH;

always @(posedge clk) begin
    if( rst ) begin
        state      <= IDLE;
        col        <= 0;
        flip_read  <= 0;
        flip_write <= 0;
    end else begin
        if( start ) begin
            flip_read  <= flip_write;
            flip_write <= gfxmode[0];
        end
        case( state )
            IDLE: if( start ) begin
                state   <= ADDRESS;
                col     <= 0;
                sy      <= next_y ^ {8{gfxmode[1]}};
                flipx   <= gfxmode[0];
                bank1   <= gfxmode[5];
                bank2   <= gfxmode[7];
                wr_line <= next_y[0];
            end
            ADDRESS: state <= TILE;
            TILE: begin
                rom_addr <= {bank2,tile,sy[2:0]};
                color    <= tx_data==8'h74 ? color1 : color2;
                state    <= FETCH;
            end
            FETCH: if( rom_ok ) begin
                col   <= col+1'd1;
                state <= (&col) ? IDLE : ADDRESS;
            end
            default: state <= IDLE;
        endcase
    end
    if( pxl_cen ) pxl <= {1'b1,grp[18:16],grp[{2'b00,bitpos}],grp[{2'b01,bitpos}]};
end

jtframe_dual_ram #(
    .AW ( 6  ),
    .DW ( 19 )
) u_line(
    .clk0  ( clk              ),
    .data0 ( {color,rom_data} ),
    .addr0 ( {wr_line,col}    ),
    .we0   ( rom_cs && rom_ok ),
    .q0    (                  ),
    .clk1  ( clk              ),
    .data1 ( 19'd0            ),
    .addr1 ( {line,x[7:3]}    ),
    .we1   ( 1'b0             ),
    .q1    ( grp              )
);

endmodule
