/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_game(
    `include "jtframe_game_ports.inc"
);

wire [23:1] cpu_addr, sub_bus_addr;
wire [15:0] cpu_dout, cpu_din, work_dout, sub_din;
wire [ 1:0] cpu_we, sub_we;
wire [ 7:0] ioc_dout;
wire [ 3:0] ciu_dout;
wire [ 3:0] tile_we = cpu_addr[1] ? {cpu_we, 2'b00} : {2'b00, cpu_we};
wire        cpu_rd, sub_rd;
wire        work_cs   = cpu_addr[23:16] == 8'h80;
wire        shared_cs = cpu_addr[23:16] == 8'h40;
wire        pal_cs    = cpu_addr[23:14] == 10'h140;
wire        tile0_sel = cpu_addr[23:16] == 8'ha0;
wire        tile1_sel = cpu_addr[23:16] == 8'hb0;
wire        sprite_cs = cpu_addr[23:12] == 12'hd00;
wire        map_cs    = cpu_addr[23:16] == 8'he0;
wire        ciu_sel   = cpu_addr[23:2] == 22'h1f8000;
wire        ciu_rd    = ciu_sel && cpu_addr[1] && cpu_rd;
wire        ciu_wr    = ciu_sel && cpu_we[0];
wire        sub_shared = sub_bus_addr[23:16] == 8'h40;
wire        ioc_cs = sub_bus_addr[23:2] == 22'h220000;
wire        motor_cs = sub_bus_addr[23:10] == 14'h2400;
wire        scr_reg = cpu_addr[23:21] == 3'b101 && cpu_addr[15:2] == 14'd0;
wire [ 3:0] scr_group = cpu_addr[19:16];
wire [ 1:0] mmr_group = scr_group == 4'd4 ? 2'd0 : scr_group == 4'd2 ? 2'd1 : 2'd2;
wire        mmr_cs = scr_reg && (scr_group == 4'd2 || scr_group == 4'd4 || scr_group == 4'd5);
wire [ 1:0] chip_flip;
wire [ 8:0] scroll_x [0:3];
wire [ 8:0] scroll_y [0:3];

assign main_addr = cpu_addr[19:1];
assign main_cs   = cpu_rd && cpu_addr[23:20] == 4'h0;
assign cpu_din   = main_cs   ? main_data :
                   work_cs   ? work_dout :
                   shared_cs ? sharedram_dout :
                   pal_cs    ? palram_dout :
                   tile0_sel ? (cpu_addr[1] ? tile0ram_dout[31:16] : tile0ram_dout[15:0]) :
                   tile1_sel ? (cpu_addr[1] ? tile1ram_dout[31:16] : tile1ram_dout[15:0]) :
                   sprite_cs ? (cpu_addr[1] ? spriteram_dout[31:16] : spriteram_dout[15:0]) :
                   map_cs    ? (cpu_addr[1] ? spritemap_dout[31:16] : spritemap_dout[15:0]) :
                   ciu_rd    ? {8'hff, 4'd0, ciu_dout} : 16'hffff;

assign sharedram_addr = cpu_addr[15:1];
assign sharedram_din  = cpu_dout;
assign sharedram_we   = shared_cs ? cpu_we : 2'b00;
assign palram_addr    = cpu_addr[13:1];
assign palram_din     = cpu_dout;
assign palram_we      = pal_cs ? cpu_we : 2'b00;

assign tile0ram_addr = cpu_addr[15:2];
assign tile1ram_addr = cpu_addr[15:2];
assign tile0ram_din  = {2{cpu_dout}};
assign tile1ram_din  = {2{cpu_dout}};
assign tile0ram_we   = tile0_sel ? tile_we : 4'd0;
assign tile1ram_we   = tile1_sel ? tile_we : 4'd0;

assign spriteram_addr = cpu_addr[11:2];
assign spriteram_din  = {2{cpu_dout}};
assign spriteram_we   = sprite_cs ? tile_we : 4'd0;
assign spritemap_addr = cpu_addr[15:2];
assign spritemap_din  = {2{cpu_dout}};
assign spritemap_we   = map_cs ? tile_we : 4'd0;

assign sub_addr    = sub_bus_addr[16:1];
assign sub_cs      = sub_rd && sub_bus_addr[23:17] == 7'd0;
assign subcpu_addr = sub_bus_addr[15:1];
assign subcpu_we   = sub_shared ? sub_we : 2'b00;
assign sub_din     = sub_cs     ? sub_data :
                     sub_shared ? sharedram2subcpu_data :
                     ioc_cs     ? {8'hff, ioc_dout} :
                     motor_cs   ? (sub_bus_addr[9:1] == 9'h101 ? 16'h0055 : 16'h0000) :
                     16'hffff;

assign dip_flip = 1'b0;

`ifdef NOMAIN
wire cpu_rst = 1'b1;
`else
wire cpu_rst = rst;
`endif
`ifdef NOSOUND
wire snd_rst = 1'b1;
`else
wire snd_rst = rst;
`endif

jttopspe_pc080sn_mmr #(
    .SIMFILE ( "mmr.bin" )
) u_mmr(
    .rst        ( rst                                  ),
    .clk        ( clk                                  ),
    .cs         ( mmr_cs                               ),
    .addr       ( {cpu_addr[20],mmr_group,cpu_addr[1]} ),
    .rnw        ( 1'b0                                 ),
    .din        ( cpu_dout                             ),
    .dsn        ( ~cpu_we                              ),
    .chip0_y0   ( scroll_y[0]                          ),
    .chip0_y1   ( scroll_y[1]                          ),
    .chip0_x0   ( scroll_x[0]                          ),
    .chip0_x1   ( scroll_x[1]                          ),
    .chip0_flip ( chip_flip[0]                         ),
    .chip1_y0   ( scroll_y[2]                          ),
    .chip1_y1   ( scroll_y[3]                          ),
    .chip1_x0   ( scroll_x[2]                          ),
    .chip1_x1   ( scroll_x[3]                          ),
    .chip1_flip ( chip_flip[1]                         ),
    .ioctl_addr ( ioctl_addr[4:0]                      ),
    .ioctl_din  ( ioctl_din                            ),
    .debug_bus  ( debug_bus                            ),
    .st_dout    ( debug_view                           )
);

jttopspe_main u_main(
    .rst      ( cpu_rst   ),
    .clk      ( clk       ),
    .LVBL     ( LVBL      ),
    .run      ( dip_pause ),
    .rom_cs   ( main_cs   ),
    .rom_ok   ( main_ok   ),
    .cpu_din  ( cpu_din   ),
    .cpu_addr ( cpu_addr  ),
    .cpu_dout ( cpu_dout  ),
    .cpu_rd   ( cpu_rd    ),
    .cpu_we   ( cpu_we    )
);

jttopspe_main #(
    .IRQ_LEVEL ( 3'd5 )
) u_sub(
    .rst      ( cpu_rst      ),
    .clk      ( clk          ),
    .LVBL     ( LVBL         ),
    .run      ( dip_pause    ),
    .rom_cs   ( sub_cs       ),
    .rom_ok   ( sub_ok       ),
    .cpu_din  ( sub_din      ),
    .cpu_addr ( sub_bus_addr ),
    .cpu_dout ( subcpu_dout  ),
    .cpu_rd   ( sub_rd       ),
    .cpu_we   ( sub_we       )
);

jttopspe_ioc u_ioc(
    .rst       ( rst                 ),
    .clk       ( clk                 ),
    .port_sel  ( sub_bus_addr[1]     ),
    .wr        ( ioc_cs && sub_we[0] ),
    .din       ( subcpu_dout[7:0]    ),
    .dout      ( ioc_dout            ),
    .dips      ( dipsw[15:0]         ),
    .joystick  ( joystick1           ),
    .ctrl_type ( status[22:20]       ),
    .joyana_l  ( joyana_l1           ),
    .joyana_r  ( joyana_r1           ),
    .dial_x    ( dial_x              ),
    .coin      ( coin[1:0]           ),
    .start     ( cab_1p[0]           ),
    .service   ( service             ),
    .tilt      ( tilt                ),
    .test_n    ( dip_test            )
);

jttopspe_workram u_workram(
    .cpu_addr ( cpu_addr[15:1]           ),
    .cpu_din  ( cpu_dout                 ),
    .cpu_we   ( work_cs ? cpu_we : 2'b00 ),
    .cpu_dout ( work_dout                ),
    .ram_addr ( workram_addr             ),
    .ram_din  ( workram_din              ),
    .ram_we   ( workram_we               ),
    .ram_dout ( workram_dout             )
);

jttopspe_snd u_snd(
    .rst         ( snd_rst          ),
    .clk         ( clk              ),
    .snd_cen     ( snd_cen          ),
    .fm_half_cen ( fm_half_cen      ),
    .pcm_cen     ( pcm_cen          ),
    .main_cs     ( ciu_rd || ciu_wr ),
    .main_addr   ( cpu_addr[1]      ),
    .main_rnw    ( !ciu_wr          ),
    .main_dout   ( cpu_dout[3:0]    ),
    .main_din    ( ciu_dout         ),
    .rom_addr    ( snd_addr         ),
    .rom_cs      ( snd_cs           ),
    .rom_data    ( snd_data         ),
    .rom_ok      ( snd_ok           ),
    .ram_addr    ( sndram_addr      ),
    .ram_din     ( sndram_din       ),
    .ram_we      ( sndram_we        ),
    .ram_dout    ( sndram_dout      ),
    .adpcm0_addr ( adpcm0_addr      ),
    .adpcm1_addr ( adpcm1_addr      ),
    .adpcm0_cs   ( adpcm0_cs        ),
    .adpcm1_cs   ( adpcm1_cs        ),
    .adpcm0_data ( adpcm0_data      ),
    .adpcm1_data ( adpcm1_data      ),
    .adpcm0_ok   ( adpcm0_ok        ),
    .adpcm1_ok   ( adpcm1_ok        ),
    .fm_l        ( fm_l             ),
    .fm_r        ( fm_r             ),
    .pcm0        ( pcm0             ),
    .pcm1        ( pcm1             )
);

jttopspe_video u_video(
    .rst           ( rst                  ),
    .clk           ( clk                  ),
    .pxl_cen       ( pxl_cen              ),
    .chip_flip     ( chip_flip            ),
    .road0_x       ( scroll_x[1]          ),
    .road0_y       ( scroll_y[1]          ),
    .road1_x       ( scroll_x[2]          ),
    .road1_y       ( scroll_y[2]          ),
    .fg_x          ( scroll_x[0]          ),
    .fg_y          ( scroll_y[0]          ),
    .bg_x          ( scroll_x[3]          ),
    .bg_y          ( scroll_y[3]          ),
    .raster_addr   ( raster_addr          ),
    .raster_data   ( workram2raster_data  ),
    .palette_addr  ( palvideo_addr        ),
    .palette_data  ( palram2video_data    ),
    .tile0ram_addr ( tile0video_addr      ),
    .tile0ram_data ( tile0ram2video_data  ),
    .tile0_addr    ( tile0_addr           ),
    .tile0_cs      ( tile0_cs             ),
    .tile0_data    ( tile0_data           ),
    .tile0_ok      ( tile0_ok             ),
    .tile1ram_addr ( tile1video_addr      ),
    .tile1ram_data ( tile1ram2video_data  ),
    .tile1_addr    ( tile1_addr           ),
    .tile1_cs      ( tile1_cs             ),
    .tile1_data    ( tile1_data           ),
    .tile1_ok      ( tile1_ok             ),
    .tilefg_addr   ( tilefg_addr          ),
    .tilefg_cs     ( tilefg_cs            ),
    .tilefg_data   ( tilefg_data          ),
    .tilefg_ok     ( tilefg_ok            ),
    .tilebg_addr   ( tilebg_addr          ),
    .tilebg_cs     ( tilebg_cs            ),
    .tilebg_data   ( tilebg_data          ),
    .tilebg_ok     ( tilebg_ok            ),
    .desc_addr     ( spritevideo_addr     ),
    .desc_data     ( spriteram2video_data ),
    .map_addr      ( spritemap_video_addr ),
    .map_data      ( spritemap2video_data ),
    .obj_addr      ( sprites_addr         ),
    .obj_cs        ( sprites_cs           ),
    .obj_data      ( sprites_data         ),
    .obj_ok        ( sprites_ok           ),
    .HS            ( HS                   ),
    .VS            ( VS                   ),
    .LHBL          ( LHBL                 ),
    .LVBL          ( LVBL                 ),
    .red           ( red                  ),
    .green         ( green                ),
    .blue          ( blue                 )
);

endmodule
