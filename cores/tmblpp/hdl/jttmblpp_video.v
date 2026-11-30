/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_video(
    input             rst,
    input             clk,
    input             pxl_cen,
    input             shifted,
    input             ctl_cs,
    input      [ 3:1] ctl_addr,
    input      [ 1:0] ctl_we,
    input      [15:0] ctl_din,
    output     [15:0] ctl_dout,
    output     [11:0] pf1_addr, pf2_addr,
    input      [15:0] pf1_data, pf2_data,
    output     [10:0] rs1_addr, rs2_addr,
    input      [15:0] rs1_data, rs2_data,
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
wire [15:0] control [0:7];
wire flash_visible;
`ifdef SIMSCENE
localparam FIXED_FLASH=1;
`else
localparam FIXED_FLASH=0;
`endif

assign ctl_dout = control[ctl_addr];
assign flip = control[0][7];
assign pf2_enabled = control[5][15];
assign sprite_pxl = obj_pxl[7:0];

wire [15:0] offset = !shifted ? 16'd0 : flip ? 16'd1 : 16'hffff;

jttmblpp_deco16_mmr #(
    .SIMFILE ( "mmr.bin" )
) u_control(
    .rst          ( rst        ),
    .clk          ( clk        ),
    .cs           ( ctl_cs     ),
    .addr         ( ctl_addr   ),
    .rnw          ( 1'b0       ),
    .din          ( ctl_din    ),
    .dsn          ( ~ctl_we    ),
    .control      ( control[0] ),
    .pf1_scrollx  ( control[1] ),
    .pf1_scrolly  ( control[2] ),
    .pf2_scrollx  ( control[3] ),
    .pf2_scrolly  ( control[4] ),
    .layer_enable ( control[5] ),
    .layer_mode   ( control[6] ),
    .bank         ( control[7] ),
    .ioctl_addr   ( 4'd0       ),
    .ioctl_din    (            ),
    .debug_bus    ( 8'd0       ),
    .st_dout      (            )
);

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

jtcninja_deco16 #(
    .COLS         ( 42      ),
    .HLAST        ( HLAST   ),
    .SCREEN_WIDTH ( 10'd320 )
) u_pf1(
    .rst        ( rst               ),
    .clk        ( clk               ),
    .pxl_cen    ( pxl_cen           ),
    .hs         ( HS                ),
    .hdump      ( hdump             ),
    .vdump      ( vdump             ),
    .flip       ( flip              ),
    .fullheight ( 1'b0              ),
    .scrollx    ( control[1]+offset ),
    .scrolly    ( control[2]        ),
    .control0   ( control[5][ 7:0]  ),
    .control1   ( control[6][ 7:0]  ),
    .bank       ( 3'd0              ),
    .pswap      ( 1'b0              ),
    .rowmajor   ( 1'b0              ),
    .ram_addr   ( pf1_addr          ),
    .ram_data   ( pf1_data          ),
    .rsram_addr ( rs1_addr          ),
    .rsram_data ( rs1_data          ),
    .rom_cs     ( tile1_cs          ),
    .rom_addr   ( tile1_addr        ),
    .rom_data   ( tile1_data        ),
    .rom_ok     ( tile1_ok          ),
    .pxl        ( pf1_pxl           )
);

jtcninja_deco16 #(
    .COLS         ( 42      ),
    .HLAST        ( HLAST   ),
    .SCREEN_WIDTH ( 10'd320 )
) u_pf2(
    .rst        ( rst               ),
    .clk        ( clk               ),
    .pxl_cen    ( pxl_cen           ),
    .hs         ( HS                ),
    .hdump      ( hdump             ),
    .vdump      ( vdump             ),
    .flip       ( flip              ),
    .fullheight ( 1'b0              ),
    .scrollx    ( control[3]+offset ),
    .scrolly    ( control[4]        ),
    .control0   ( control[5][15:8]  ),
    .control1   ( control[6][15:8]  ),
    .bank       ( 3'd0              ),
    .pswap      ( 1'b0              ),
    .rowmajor   ( 1'b0              ),
    .ram_addr   ( pf2_addr          ),
    .ram_data   ( pf2_data          ),
    .rsram_addr ( rs2_addr          ),
    .rsram_data ( rs2_data          ),
    .rom_cs     ( tile2_cs          ),
    .rom_addr   ( tile2_addr        ),
    .rom_data   ( tile2_data        ),
    .rom_ok     ( tile2_ok          ),
    .pxl        ( pf2_pxl           )
);

jtcninja_decospr #(
    .CODEW       ( 13          ),
    .XBASE       ( 9'd304      ),
    .XFLIP_BASE  ( 9'd319      ),
    .FIXED_FLASH ( FIXED_FLASH )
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
