/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_bg(
    input             rst,
    input             clk,
    input             pxl_cen,
    input      [ 8:0] hdump,
    input      [ 8:0] vdump,
    input             flip,
    input      [ 4:0] bgsel,

    output     [12:0] map_addr,
    input      [ 7:0] map_data,

    output     [14:2] rom_addr,
    input      [31:0] rom_data,
    input             rom_ok,

    output     [ 6:0] pxl
);

wire [ 7:0] tile;
wire [12:0] tile_addr;
wire [ 6:0] scr_pxl;
reg  [ 7:0] bgcode, bgattr;
reg         attr, attr_l;

assign map_addr = { bgsel[3:0], attr, tile };
assign rom_addr = { tile_addr[12:5], tile_addr[3], tile_addr[4], tile_addr[2:0] };
assign pxl      = bgsel[4] ? scr_pxl : 7'd0;

always @(posedge clk) begin
    if( rst ) begin
        attr   <= 0;
        attr_l <= 0;
    end else begin
        attr   <= ~attr;
        attr_l <= attr;
    end
    if( attr_l ) bgattr <= map_data; else bgcode <= map_data;
end

jtframe_tilemap #(
    .SIZE         ( 16     ),
    .VA           ( 8      ),
    .CW           ( 8      ),
    .PW           ( 7      ),
    .BPP          ( 3      ),
    .XOR_HFLIP    ( 1      ),
    .ROM_HFLIP    ( 0      ),
    .HDUMP_OFFSET ( 9'h1f8 )
) u_tilemap(
    .rst       ( rst            ),
    .clk       ( clk            ),
    .pxl_cen   ( pxl_cen        ),
    .vdump     ( vdump          ),
    .hdump     ( hdump          ),
    .blankn    ( 1'b1           ),
    .flip      ( flip           ),
    .vram_addr ( tile           ),
    .code      ( bgcode         ),
    .pal       ( bgattr[3:0]    ),
    .hflip     ( 1'b0           ),
    .vflip     ( bgattr[7]      ),
    .rom_addr  ( tile_addr      ),
    .rom_data  ( rom_data[23:0] ),
    .rom_cs    (                ),
    .rom_ok    ( rom_ok         ),
    .pxl       ( scr_pxl        )
);

endmodule
