/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_video(
    input             rst, clk, pxl_cen,
    output            HS, VS,
    output            LHBL, LVBL,
    output     [ 8:0] cpu_v,
    output            ym_cen, flip,
    input             reg_cs,
    input      [ 3:0] reg_addr,
    input             cpu_wr_n,
    input      [ 7:0] cpu_dout,
    input             busak_n,
    output            busrq_n,
    output     [12:0] dma_addr,
    input      [ 7:0] dma_data,
    output     [ 9:0] charam_addr, tile_addr, color_addr,
    output     [ 6:0] shade_addr,
    input      [15:0] charam_data, tile_data, color_data, shade_data,
    output     [13:2] fix_addr,
    output     [14:2] scr_addr,
    output     [16:2] back_addr, obj_addr,
    output     [14:1] idx_addr, desc_addr,
    output            fix_cs, scr_cs, back_cs, obj_cs, idx_cs, desc_cs,
    input             fix_ok, scr_ok, back_ok, obj_ok, idx_ok, desc_ok,
    input      [31:0] fix_data, scr_data, back_data, obj_data,
    input      [15:0] idx_data, desc_data,
    output     [ 3:0] red, green, blue,
    output     [ 1:0] late,
    input      [ 7:0] debug_bus,
    output     [ 7:0] st_dout,
    input      [ 3:0] ioctl_addr,
    output     [ 7:0] ioctl_din,
    input      [ 3:0] gfx_en
);

localparam PREFETCH = 9;

wire [31:0] fix_planes, back_planes, scr_planes;
wire [16:2] back_raw;
wire [14:2] scr_raw;
wire [ 8:0] hdump, vdump, vrender;
wire [15:0] hscan, x, bx, map_x;
wire [ 8:0] vscan, by, map_y, scr_x, scr_y;
wire [ 7:0] fix_pxl, scr_pxl, back_pxl, obj_pxl;
wire [ 9:0] fix_vram, scr_vram, list_addr;
wire [ 8:0] fix_code;
wire        lhbl, lvbl, scr_en, list_we, dma_cen, dma_line, dma_start;
reg         dma_line_l;

assign cpu_v       = hdump>=9'd245 && hdump<=9'd255 ? vrender : vdump;
assign dma_line    = !rst && cpu_v==9'd496;
assign dma_start   = dma_line && !dma_line_l;
assign dma_cen     = pxl_cen && !hdump[0];
assign ym_cen      = rst || (pxl_cen && hdump[1:0]==0);
assign hscan       = hdump>=9'd320 ? {10'h3ff,hdump[5:0]} : {7'd0,hdump};
assign vscan       = {1'b0,vdump[7:0]};
assign x           = hscan + PREFETCH[15:0];
assign bx          = map_x + (flip ? 16'd255-x : x);
assign by          = map_y + (vscan ^ {1'b0,{8{flip}}});
assign back_addr   = {back_raw[16:7],back_raw[6]^flip,back_raw[5:2]};
assign scr_addr    = {scr_raw[14:7],scr_raw[6]^flip,scr_raw[5:2]};
assign charam_addr = {fix_vram[4:0],fix_vram[9:5]};
assign tile_addr   = {scr_vram[4:0],scr_vram[9:5]};
assign fix_code    = {charam_data[14],charam_data[7:0]};

generate
    genvar i, j;
    for (i=0;i<8;i=i+1) begin : pixel
        for (j=0;j<4;j=j+1) begin : plane
            assign fix_planes [8*j+7-i] = fix_data [4*(i^1)+j];
            assign back_planes[8*j+7-i] = back_data[4*(i^1)+j];
            assign scr_planes [8*j+7-i] = scr_data [4*(i^1)+j];
        end
    end
endgenerate

always @(posedge clk) begin
    dma_line_l <= dma_line;
end

jtframe_vtimer #(
    .HCNT_END ( 383 ),
    .HB_START ( 255 ),
    .HB_END   ( 383 ),
    .HS_START ( 293 ),
    .HS_END   ( 325 ),
    .H_VNEXT  ( 255 ),
    .V_START  ( 220 ),
    .VCNT_END ( 511 ),
    .VB_START ( 495 ),
    .VB_END   ( 271 ),
    .H_VSYNC  ( 245 ),
    .VS_START ( 223 ),
    .VS_END   ( 231 )
) u_timer(
    .clk      ( clk     ),
    .pxl_cen  ( pxl_cen ),
    .H        ( hdump   ),
    .vdump    ( vdump   ),
    .vrender  ( vrender ),
    .vrender1 (         ),
    .Hinit    (         ),
    .Vinit    (         ),
    .HS       ( HS      ),
    .VS       ( VS      ),
    .LHBL     ( lhbl    ),
    .LVBL     ( lvbl    )
);

jtargus_scroll_mmr u_mmr(
    .rst          ( rst             ),
    .clk          ( clk             ),
    .cs           ( reg_cs          ),
    .addr         ( reg_addr        ),
    .rnw          ( cpu_wr_n        ),
    .din          ( cpu_dout        ),
    .dout         (                 ),
    .flip         ( flip            ),
    .map_x        ( map_x           ),
    .map_y        ( map_y           ),
    .scr_x        ( scr_x           ),
    .scr_y        ( scr_y           ),
    .scr_en       ( scr_en          ),
    .ioctl_addr   ( ioctl_addr      ),
    .ioctl_din    ( ioctl_din       ),
    .debug_bus    ( debug_bus       ),
    .st_dout      ( st_dout         )
);

jtframe_tilemap #(
    .CW           ( 9         ),
    .XOR_HFLIP    ( 1         ),
    .HDUMP_OFFSET ( -PREFETCH )
) u_fix(
    .rst       ( rst               ),
    .clk       ( clk               ),
    .pxl_cen   ( pxl_cen           ),
    .hdump     ( hscan[8:0]        ),
    .vdump     ( vdump             ),
    .blankn    ( 1'b1              ),
    .flip      ( flip              ),
    .vram_addr ( fix_vram          ),
    .code      ( fix_code          ),
    .pal       ( charam_data[11:8] ),
    .hflip     ( charam_data[12]   ),
    .vflip     ( charam_data[13]   ),
    .rom_addr  ( fix_addr          ),
    .rom_cs    ( fix_cs            ),
    .rom_ok    ( fix_ok            ),
    .rom_data  ( fix_planes        ),
    .pxl       ( fix_pxl           )
);

jtargus_scroll u_scroll(
    .rst       ( rst         ),
    .clk       ( clk         ),
    .pxl_cen   ( pxl_cen     ),
    .hdump     ( bx          ),
    .vdump     ( by          ),
    .flip      ( flip        ),
    .idx_addr  ( idx_addr    ),
    .idx_cs    ( idx_cs      ),
    .idx_ok    ( idx_ok      ),
    .idx_data  ( idx_data    ),
    .desc_addr ( desc_addr   ),
    .desc_cs   ( desc_cs     ),
    .desc_ok   ( desc_ok     ),
    .desc_data ( desc_data   ),
    .rom_addr  ( back_raw    ),
    .rom_cs    ( back_cs     ),
    .rom_ok    ( back_ok     ),
    .rom_data  ( back_planes ),
    .pxl       ( back_pxl    ),
    .late      ( late[0]     )
);

jtframe_scroll #(
    .SIZE      ( 16 ),
    .CW        (  8 ),
    .VA        ( 10 ),
    .XOR_HFLIP (  1 )
) u_scr(
    .rst       ( rst             ),
    .clk       ( clk             ),
    .pxl_cen   ( pxl_cen         ),
    .hs        ( HS              ),
    .blankn    ( 1'b1            ),
    .scrx      ( scr_x           ),
    .scry      ( scr_y           ),
    .hdump     ( x[8:0]          ),
    .vdump     ( vscan           ),
    .flip      ( flip            ),
    .vram_addr ( scr_vram        ),
    .code      ( tile_data[7:0]  ),
    .pal       ( tile_data[11:8] ),
    .hflip     ( tile_data[12]   ),
    .vflip     ( tile_data[13]   ),
    .rom_addr  ( scr_raw         ),
    .rom_cs    ( scr_cs          ),
    .rom_ok    ( scr_ok          ),
    .rom_data  ( scr_planes      ),
    .pxl       ( scr_pxl         )
);

jtargus_objdma u_objdma(
    .rst          ( rst             ),
    .clk          ( clk             ),
    .cen          ( dma_cen         ),
    .start        ( dma_start       ),
    .busak_n      ( busak_n         ),
    .busrq_n      ( busrq_n         ),
    .dma_addr     ( dma_addr        ),
    .list_addr    ( list_addr       ),
    .list_we      ( list_we         )
);

jtargus_obj u_obj(
    .rst       ( rst       ),
    .clk       ( clk       ),
    .pxl_cen   ( pxl_cen   ),
    .hdump     ( hdump     ),
    .vrender   ( vrender   ),
    .flip      ( flip      ),
    .list_we   ( list_we   ),
    .list_addr ( list_addr ),
    .list_data ( dma_data  ),
    .rom_addr  ( obj_addr  ),
    .rom_cs    ( obj_cs    ),
    .rom_ok    ( obj_ok    ),
    .rom_data  ( obj_data  ),
    .pxl       ( obj_pxl   ),
    .late      ( late[1]   )
);

jtargus_colmix u_colmix(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .lhbl       ( lhbl       ),
    .lvbl       ( lvbl       ),
    .LHBL       ( LHBL       ),
    .LVBL       ( LVBL       ),
    .fix_pxl    ( fix_pxl    ),
    .back_pxl   ( back_pxl   ),
    .scr_pxl    ( scr_pxl    ),
    .obj_pxl    ( obj_pxl    ),
    .scr_en     ( scr_en     ),
    .color_addr ( color_addr ),
    .shade_addr ( shade_addr ),
    .color_data ( color_data ),
    .shade_data ( shade_data ),
    .red        ( red        ),
    .green      ( green      ),
    .blue       ( blue       ),
    .gfx_en     ( gfx_en     )
);

endmodule
