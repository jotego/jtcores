/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_game(
    `include "jtframe_game_ports.inc"
);

wire [7:0] gfxmode, cpu_dout;
wire video_rst;
localparam [21:0] PALETTE = `PALETTE_START;
wire palette_we = prom_we && prog_addr[21:11]==PALETTE[21:11];

assign wram_din   = cpu_dout;
assign txram_din  = cpu_dout;
assign objram_din = cpu_dout;
assign dip_flip   = !dipsw[14];
assign debug_view = gfxmode;

`ifdef NOMAIN
wire loading;
assign video_rst = rst || loading;
assign {cpu_dout,wram_addr,txram_addr,objram_addr,mcu_addr,main_addr} = 0;
assign {wram_we,txram_we,objram_we,main_cs,psg0,psg1} = 0;

jtchkpop_scene u_scene(
    .clk       ( clk       ),
    .rst       ( rst       ),
    .gfxmode   ( gfxmode   ),
    .loading   ( loading   ),
    .bmap_addr ( bmap_addr ),
    .bmap_cs   ( bmap_cs   ),
    .bmap_we   ( bmap_we   ),
    .bmap_din  ( bmap_din  ),
    .bmap_dsn  ( bmap_dsn  ),
    .bmap_ok   ( bmap_ok   )
);
`else
assign video_rst = rst;

jtchkpop_main u_main(
    .rst         ( rst         ),
    .clk         ( clk         ),
    .cen3        ( cen3        ),
    .cen1p5      ( cen1p5      ),
    .cen_mcu     ( cen_mcu     ),
    .lvbl        ( LVBL        ),
    .dip_pause   ( dip_pause   ),
    .joy1        ( joystick1   ),
    .joy2        ( joystick2   ),
    .start       ( cab_1p[1:0] ),
    .coin        ( coin[1:0]   ),
    .service     ( service     ),
    .tilt        ( tilt        ),
    .dipsw       ( dipsw[23:0] ),
    .gfxmode     ( gfxmode     ),
    .cpu_dout    ( cpu_dout    ),
    .wram_addr   ( wram_addr   ),
    .mcu_addr    ( mcu_addr    ),
    .txram_addr  ( txram_addr  ),
    .objram_addr ( objram_addr ),
    .wram_we     ( wram_we     ),
    .txram_we    ( txram_we    ),
    .objram_we   ( objram_we   ),
    .wram_data   ( wram_dout   ),
    .txram_data  ( txram_dout  ),
    .objram_data ( objram_dout ),
    .mcu_data    ( mcu_data    ),
    .psg0        ( psg0        ),
    .psg1        ( psg1        ),
    .main_addr   ( main_addr   ),
    .main_cs     ( main_cs     ),
    .main_data   ( main_data   ),
    .main_ok     ( main_ok     ),
    .bmap_addr   ( bmap_addr   ),
    .bmap_cs     ( bmap_cs     ),
    .bmap_we     ( bmap_we     ),
    .bmap_din    ( bmap_din    ),
    .bmap_dsn    ( bmap_dsn    ),
    .bmap_data   ( bmap_data   ),
    .bmap_ok     ( bmap_ok     )
);
`endif

jtchkpop_video u_video(
    .rst       ( video_rst        ),
    .clk       ( clk              ),
    .pxl_cen   ( pxl_cen          ),
    .gfxmode   ( gfxmode          ),
    .gfx_en    ( gfx_en           ),
    .tx_addr   ( txv_addr         ),
    .tx_data   ( txram2txv_data   ),
    .spr_addr  ( objv_addr        ),
    .spr_data  ( objram2objv_data ),
    .char_addr ( char_addr        ),
    .obj_addr  ( obj_addr         ),
    .char_cs   ( char_cs          ),
    .obj_cs    ( obj_cs           ),
    .char_data ( char_data        ),
    .obj_data  ( obj_data         ),
    .char_ok   ( char_ok          ),
    .obj_ok    ( obj_ok           ),
    .bmap_addr ( bmapv_addr       ),
    .bmap_cs   ( bmapv_cs         ),
    .bmap_data ( bmapv_data       ),
    .bmap_ok   ( bmapv_ok         ),
    .prom_addr ( prog_addr[10:0]  ),
    .prom_data ( prog_data[3:0]   ),
    .prom_we   ( palette_we       ),
    .lhbl      ( LHBL             ),
    .lvbl      ( LVBL             ),
    .hs        ( HS               ),
    .vs        ( VS               ),
    .red       ( red              ),
    .green     ( green            ),
    .blue      ( blue             )
);

endmodule
