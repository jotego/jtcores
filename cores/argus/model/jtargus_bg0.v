/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 20-12-2026 */

module jtargus_bg0(
    input             rst, clk, pxl_cen,
    input      [ 8:0] h,
    input      [ 7:0] ly,
    input             flip,
    input             scroll_wr,
    input      [ 1:0] addr,
    input      [ 7:0] din,
    output     [14:0] index_addr, desc_addr,
    output     [16:0] gfx_addr,
    input      [ 7:0] index_byte, tile_data, gfx_data,
    output     [ 7:0] map_addr, pal_addr
);

reg  [3:0] select_l;
reg  [7:0] data_l;
reg  [4:0] clocks_l;
wire [3:0] select_now, load;
wire [2:0] phase_x, phase;
wire [7:0] phase_n;
wire [4:0] clocks, rise;
wire [13:0] index_word, desc_word;
wire reverse_x;
wire       scan_x7 = (h[8] ? h[7] : h[6]) ^ flip;
wire [8:0] scan_x = {~h[8], scan_x7, h[6:0] ^ {7{flip}}};

assign select_now = scroll_wr ? 4'b0001 << addr : 4'd0;
assign load       = select_l & ~select_now;
assign phase      = phase_x ^ {3{flip}};
assign phase_n    = ~(8'b1 << phase);
assign clocks     = {phase_n[4] & phase_n[6], phase_n[0] & phase_n[2],
                     phase_n[0], phase_n[6], phase_n[2]};
assign rise       = clocks & ~clocks_l & {5{pxl_cen}};
assign index_addr = {index_word, phase[1]};
assign desc_addr  = {desc_word, phase[1]};

always @(posedge clk) begin
    if (rst) begin
        select_l <= 0;
        data_l   <= 0;
        clocks_l <= 0;
    end else begin
        select_l <= select_now;
        if (scroll_wr) data_l <= din;
        if (pxl_cen) clocks_l <= clocks;
    end
end

jtargus_map u_map(
    .rst         ( rst                 ),
    .clk         ( clk                 ),
    .ly          ( ly                  ),
    .scroll_data ( data_l              ),
    .invert_y    ( flip                ),
    .invert_msb  ( flip                ),
    .half_xor    ( ~reverse_x          ),
    .map_we      ( load[2]             ),
    .map_high_we ( load[3]             ),
    .ram_we      ( 1'b0                ),
    .low_cen     ( rise[3]             ),
    .index_cen   ( rise[0]             ),
    .code_cen    ( rise[1]             ),
    .index_byte  ( index_byte          ),
    .low_d3      (                     ),
    .low_d6      (                     ),
    .high_d3     (                     ),
    .tile_data   ( tile_data           ),
    .scan_x      ( scan_x              ),
    .x_low_we    ( load[0]             ),
    .x_high_we   ( load[1]             ),
    .x_cen       ( pxl_cen             ),
    .phase_x     ( phase_x             ),
    .reverse_x   ( reverse_x           ),
    .index_word  ( index_word          ),
    .desc_word   ( desc_word           ),
    .gfx_addr    ( gfx_addr            ),
    .map_group   (                     ),
    .gfx_bank    (                     ),
    .tile_code   (                     ),
    .desc_hi     (                     ),
    .desc_lo     (                     ),
    .desc_row    (                     ),
    .ram_row     (                     ),
    .gfx_y       (                     ),
    .gfx_x       (                     ),
    .byte_cen    ( pxl_cen && phase[0] ),
    .color_cen   ( rise[4]             ),
    .attr_cen    ( rise[2]             ),
    .pxl_cen     ( pxl_cen             ),
    .gfx_data    ( gfx_data            ),
    .map_addr    ( map_addr            ),
    .pal_addr    ( pal_addr            )
);

endmodule
