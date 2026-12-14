/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_video(
    input             rst,
    input             clk,
    input             pxl_cen,
    input             shifted,
    input      [13:1] cpu_addr,
    input      [ 1:0] cpu_we,
    input      [15:0] cpu_dout,
    input             ctl_cs, pf1_cs, pf2_cs, rs_cs,
    output     [15:0] ctl_dout, pf1_dout, pf2_dout, rs_dout,
    output     [ 9:0] sprite_addr,
    input      [15:0] sprite_data,
    output            tile1_cs, tile2_cs, obj_cs,
    output     [19:2] obj_addr,
    output     [19:2] tile1_addr, tile2_addr,
    input      [31:0] obj_data, tile1_data, tile2_data,
    input             obj_ok, tile1_ok, tile2_ok,
    output     [ 7:0] pf1_pxl, pf2_pxl, sprite_pxl,
    output            pf2_enabled,
    output            flip,
    output            LHBL, LVBL, HS, VS
);

localparam [8:0] HLAST=9'd441;
wire [8:0] hdump, vdump, vrender;
wire [11:0] obj_pxl;
wire flash_visible;
`ifdef SIMSCENE
localparam FIXED_FLASH=1;
localparam PF1_FILE="pf1.bin", PF2_FILE="pf2.bin", RS_FILE="rs.bin", MMR_FILE="mmr.bin";
`else
localparam FIXED_FLASH=0;
localparam PF1_FILE="", PF2_FILE="", RS_FILE="", MMR_FILE="";
`endif

assign sprite_pxl = obj_pxl[7:0];

wire [15:0] offset = !shifted ? 16'd0 : flip ? 16'd1 : 16'hffff;

`ifdef SIMSCENE
jttmblpp_video_scene_mmr #(
    .SIMFILE ( "mmr.bin" ),
    .SEEK    ( 16        )
) u_scene(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .cs            ( 1'b0          ),
    .addr          ( 2'd0          ),
    .rnw           ( 1'b1          ),
    .din           ( 8'd0          ),
    .flash_visible ( flash_visible ),
    .ioctl_addr    ( 2'd0          ),
    .ioctl_din     (               ),
    .debug_bus     ( 8'd0          ),
    .st_dout       (               )
);
`else
assign flash_visible = 1'b0;
`endif

jtframe_vtimer #(
    .HB_START ( 9'd319 ),
    .HB_END   ( HLAST  ),
    .HS_START ( 9'd364 ),
    .HINIT    ( 9'd319 ),
    .VB_START ( 9'd247 ),
    .VB_END   ( 9'd7   ),
    .VCNT_END ( 9'd273 ),
    .VS_START ( 9'd254 )
) u_timer(
    .clk      ( clk     ),
    .pxl_cen  ( pxl_cen ),
    .vdump    ( vdump   ),
    .vrender  ( vrender ),
    .vrender1 (         ),
    .H        ( hdump   ),
    .Hinit    (         ),
    .Vinit    (         ),
    .LHBL     ( LHBL    ),
    .LVBL     ( LVBL    ),
    .HS       ( HS      ),
    .VS       ( VS      )
);

jtcninja_deco16ic #(
    .SIMFILE1     ( PF1_FILE  ),
    .SIMFILE2     ( PF2_FILE  ),
    .SIMFILRS     ( RS_FILE   ),
    .MMRFILE      ( MMR_FILE  ),
    .COLS         ( 42        ),
    .HLAST        ( HLAST     ),
    .SCREEN_WIDTH ( 10'd320   )
) u_tilegen(
    .rst            ( rst                            ),
    .clk            ( clk                            ),
    .pxl_cen        ( pxl_cen                        ),
    .render_en      ( 2'b11                           ),
    .hs             ( HS                             ),
    .hdump          ( hdump                          ),
    .vdump          ( vdump                          ),
    .flip           ( flip                           ),
    .fullheight     ( 1'b0                           ),
    .scrollx_offset ( offset                         ),
    .cpu_addr       ( cpu_addr[12:1]                 ),
    .cpu_dout       ( cpu_dout                       ),
    .pf1_we         ( {2{pf1_cs}} & cpu_we           ),
    .pf2_we         ( {2{pf2_cs}} & cpu_we           ),
    .ctrl_addr      ( cpu_addr[3:1]                  ),
    .ctrl_cs        ( ctl_cs                         ),
    .cpu_rnw        ( !(|cpu_we)                     ),
    .cpu_dsn        ( ~cpu_we                        ),
    .ctrl_dout      ( ctl_dout                       ),
    .flip_ctl       ( flip                           ),
    .pf2_enabled    ( pf2_enabled                    ),
    .pf1_dout       ( pf1_dout                       ),
    .pf2_dout       ( pf2_dout                       ),
    .bank_ctl       (                                ),
    .pf1_pswap      ( 1'b0                           ),
    .pf2_pswap      ( 1'b0                           ),
    .pf1_rowmajor   ( 1'b0                           ),
    .pf2_rowmajor   ( 1'b0                           ),
    .pf1_bank       ( 3'd0                           ),
    .pf2_bank       ( 3'd0                           ),
    .rs_split       ( 1'b1                           ),
    .rs_addr        ( {cpu_addr[13], cpu_addr[10:1]} ),
    .rs_we          ( {2{rs_cs}} & cpu_we            ),
    .rs_dout        ( rs_dout                        ),
    .pf1_pxl        ( pf1_pxl                        ),
    .pf2_pxl        ( pf2_pxl                        ),
    .pf1_romcs      ( tile1_cs                       ),
    .pf1_roma       ( tile1_addr                     ),
    .pf1_romdata    ( tile1_data                     ),
    .pf1_romok      ( tile1_ok                       ),
    .pf2_romcs      ( tile2_cs                       ),
    .pf2_roma       ( tile2_addr                     ),
    .pf2_romdata    ( tile2_data                     ),
    .pf2_romok      ( tile2_ok                       ),
    .ioctl_addr     ( 4'd0                           ),
    .ioctl_din      (                                ),
    .debug_bus      ( 8'd0                           ),
    .st_dout        (                                )
);

jtcninja_decospr #(
    .CODEW       ( 13          ),
    .XBASE       ( 9'd304      ),
    .XFLIP_BASE  ( 9'd319      ),
    .FIXED_FLASH ( FIXED_FLASH ),
    .XVIS_END    ( 9'd319      )
) u_sprites(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .pxl_cen       ( pxl_cen       ),
    .flip          ( flip          ),
    .pswap         ( 1'b0          ),
    .HS            ( HS            ),
    .LHBL          ( LHBL          ),
    .LVBL          ( LVBL          ),
    .vrender       ( vrender       ),
    .flash_visible ( flash_visible ),
    .hdump         ( hdump         ),
    .oram_addr     ( sprite_addr   ),
    .oram_dout     ( sprite_data   ),
    .rom_cs        ( obj_cs        ),
    .rom_addr      ( obj_addr      ),
    .rom_data      ( obj_data      ),
    .rom_ok        ( obj_ok        ),
    .pxl           ( obj_pxl       )
);

endmodule
