/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_video(
    input             rst, clk, pxl_cen, flip, pal_bank,
    input      [ 3:0] gfx_en,
    output     [ 8:0] h, v, vrender,
    output            hinit, vblank, io_run,
    output     [15:2] bg_addr,
    output            bg_cs,
    output reg        tile_cs,
    input             bg_ok, tile_ok,
    input      [31:0] bg_data,
    output     [ 9:0] tx_addr,
    input      [15:0] tx_data,
    output reg [10:0] tile_addr,
    input      [15:0] tile_data,
    output     [ 7:0] lookup_addr,
    input      [ 3:0] lookup_data,
    input      [ 7:0] obj_color,
    output     [ 7:0] rgb_addr,
    input      [ 3:0] r_data, g_data, b_data,
    output     [ 7:0] red, green, blue,
    output            LHBL, LVBL, HS, VS
);

wire lh, lv;
wire [3:0] bg;
wire [8:0] ahead = h>=375 ? h-9'd375 : h+9'd9;
wire [10:0] map_addr;
wire [5:0] col = (flip ? 6'd35-map_addr[5:0] : map_addr[5:0])-6'd2;
wire [4:0] row = (flip ? 5'd27-map_addr[10:6] : map_addr[10:6])+5'd2;
wire [10:0] tile_req;
wire tile_valid;
reg [10:0] saved_addr;
reg [15:0] saved;
reg loaded;
wire match = loaded && saved_addr==tile_req;
wire [15:0] planes = {saved[15:12],saved[7:4],saved[11:8],saved[3:0]};
wire [7:0] tx;

always @(posedge clk) begin
    if( rst ) begin
        tile_cs   <= 0;
        tile_addr <= 0;
        loaded    <= 0;
    end else if( tile_cs ) begin
        if( tile_ok ) begin
            saved_addr <= tile_addr;
            saved      <= tile_data;
            loaded     <= 1;
            tile_cs    <= 0;
        end
    end else if( tile_valid && !match ) begin
        tile_addr <= tile_req;
        tile_cs   <= 1;
    end
end

jtliblra_bitmap u_bitmap(
    .rst     ( rst     ),
    .clk     ( clk     ),
    .pxl_cen ( pxl_cen ),
    .flip    ( flip    ),
    .h       ( h       ),
    .v       ( v       ),
    .addr    ( bg_addr ),
    .cs      ( bg_cs   ),
    .ok      ( bg_ok   ),
    .data    ( bg_data ),
    .pxl     ( bg      )
);

assign tx_addr = col[5] ? {col[4:0],row} : {row,col[4:0]};
assign lookup_addr = tx;

jtliblra_timing u_timing(
    .clk     ( clk     ),
    .pxl_cen ( pxl_cen ),
    .h       ( h       ),
    .v       ( v       ),
    .vrender ( vrender ),
    .hinit   ( hinit   ),
    .LHBL    ( lh      ),
    .LVBL    ( lv      ),
    .HS      ( HS      ),
    .VS      ( VS      ),
    .vblank  ( vblank  ),
    .io_run  ( io_run  )
);

jtframe_tilemap #(
    .VA     ( 11 ),
    .CW     ( 8  ),
    .PW     ( 8  ),
    .BPP    ( 2  ),
    .MAP_HW ( 9  ),
    .MAP_VW ( 8  )
) u_text(
    .rst       ( rst           ),
    .clk       ( clk           ),
    .pxl_cen   ( pxl_cen       ),
    .vdump     ( v             ),
    .hdump     ( ahead         ),
    .blankn    ( lv            ),
    .flip      ( 1'b0          ),
    .vram_addr ( map_addr      ),
    .code      ( tx_data[7:0]  ),
    .pal       ( tx_data[13:8] ),
    .hflip     ( flip          ),
    .vflip     ( flip          ),
    .rom_addr  ( tile_req      ),
    .rom_data  ( planes        ),
    .rom_cs    ( tile_valid    ),
    .rom_ok    ( match         ),
    .pxl       ( tx            )
);

jtliblra_colmix u_mix(
    .clk       ( clk         ),
    .pxl_cen   ( pxl_cen     ),
    .lh        ( lh          ),
    .lv        ( lv          ),
    .gfx_en    ( gfx_en      ),
    .pal_bank  ( pal_bank    ),
    .bg        ( bg          ),
    .tx_pen    ( tx[1:0]     ),
    .tx_color  ( lookup_data ),
    .obj_color ( obj_color   ),
    .rgb_addr  ( rgb_addr    ),
    .r_data    ( r_data      ),
    .g_data    ( g_data      ),
    .b_data    ( b_data      ),
    .red       ( red         ),
    .green     ( green       ),
    .blue      ( blue        ),
    .LHBL      ( LHBL        ),
    .LVBL      ( LVBL        )
);

endmodule
