/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_game(
    `include "jtframe_game_ports.inc"
);

wire [15:0] ma, sa, sub_dout;
wire [ 7:0] md, rgb_addr;
wire [ 8:0] h, vrender;
wire [ 7:0] obj_color;
wire signed [10:0] voice_mix;
wire hinit;
wire [ 7:0] tx_byte = ma[10] ? tx_dout[15:8] : tx_dout[7:0];
wire tx_wr, sub_rst, snd_rst, flip, pal_bank, vblank, io_run;
reg  [ 8:0] snd_div;
wire snd_tick = wsg_cen && snd_div==9'd399;

always @(posedge clk) begin
    if( rst || snd_tick ) snd_div <= 0;
    else if( wsg_cen ) snd_div <= snd_div+1'd1;
end

assign main_addr     = ma[14:0];
assign sndrom_addr   = sa[12:0];
assign tx_addr       = ma[9:0];
assign tx_din        = {2{md}};
assign tx_we         = {2{tx_wr}} & {ma[10],~ma[10]};
assign obj_addr      = ma[12:0];
assign obj_din       = md;
assign shared_addr   = ma[10:0];
assign shared_din    = md;
assign subshare_dout = sub_dout[7:0];
assign wsg_addr      = ma[9:0];
assign wsg_din       = md;
assign sndwsg_addr   = sa[9:0];
assign palr_addr     = rgb_addr;
assign palg_addr     = rgb_addr;
assign palb_addr     = rgb_addr;
assign dip_flip      = flip;
assign debug_view    = {5'd0,snd_rst,sub_rst,pal_bank};

assign tiles_addr[12] = 0;
assign wsg_mix = {~voice_mix[10],voice_mix[9:0]};

jtliblra_snd u_sound(
    .rst       ( rst         ),
    .clk       ( clk         ),
    .cen       ( wsg8_cen    ),
    .main_we   ( wsg_we      ),
    .snd_we    ( sndwsg_we   ),
    .main_addr ( wsg_addr    ),
    .snd_addr  ( sndwsg_addr ),
    .main_data ( wsg_din     ),
    .snd_data  ( sndwsg_dout ),
    .wave_addr ( wave_addr   ),
    .wave_data ( wave_data   ),
    .mix       ( voice_mix   )
);

jtliblra_obj u_obj(
    .rst      ( rst              ),
    .clk      ( clk              ),
    .pxl_cen  ( pxl_cen          ),
    .hinit    ( hinit            ),
    .flip     ( flip             ),
    .h        ( h                ),
    .vrender  ( vrender          ),
    .ram_addr ( objvid_addr      ),
    .ram_data ( obj2objvid_data  ),
    .rom_addr ( sprites_addr     ),
    .rom_cs   ( sprites_cs       ),
    .rom_ok   ( sprites_ok       ),
    .rom_data ( sprites_data     ),
    .lut_addr ( objlut_addr      ),
    .lut_data ( objlut_data      ),
    .pxl      ( obj_color        )
);

jtliblra_main u_main(
    .rst          ( rst                  ),
    .clk          ( clk                  ),
    .cen          ( pxl_cen              ),
    .vblank       ( vblank               ),
    .snd_tick     ( snd_tick             ),
    .addr         ( ma                   ),
    .snd_addr     ( sa                   ),
    .dout         ( md                   ),
    .snd_dout     ( sndwsg_dout          ),
    .rom_cs       ( main_cs              ),
    .sndrom_cs    ( sndrom_cs            ),
    .rom_ok       ( main_ok              ),
    .snd_rom_ok   ( sndrom_ok            ),
    .rom_data     ( main_data            ),
    .snd_rom_data ( sndrom_data          ),
    .tx_data      ( tx_byte              ),
    .obj_data     ( obj_dout             ),
    .share_data   ( shared_dout          ),
    .wsg_data     ( wsg_dout             ),
    .snd_wsg_data ( wsg2sndwsg_data      ),
    .io_run       ( io_run               ),
    .service      ( service              ),
    .test_mode    ( dip_test & dipsw[19] ),
    .cabinet      ( dipsw[18]            ),
    .right1       ( joystick1            ),
    .right2       ( joystick2            ),
    .left1        ( joystick3[3:0]       ),
    .left2        ( joystick4[3:0]       ),
    .start        ( cab_1p[1:0]          ),
    .coin         ( coin[1:0]            ),
    .dsw1         ( dipsw[7:0]           ),
    .dsw2         ( dipsw[15:8]          ),
    .flip         ( flip                 ),
    .tx_we        ( tx_wr                ),
    .obj_we       ( obj_we               ),
    .share_we     ( shared_we            ),
    .wsg_we       ( wsg_we               ),
    .snd_wsg_we   ( sndwsg_we            ),
    .sub_rst      ( sub_rst              ),
    .snd_rst      ( snd_rst              ),
    .pal_bank     ( pal_bank             )
);

jtliblra_sub u_sub(
    .rst        ( rst | sub_rst        ),
    .clk        ( clk                  ),
    .vblank     ( vblank               ),
    .rom_addr   ( subrom_addr          ),
    .rom_cs     ( subrom_cs            ),
    .rom_ok     ( subrom_ok            ),
    .rom_data   ( subrom_data          ),
    .ram_addr   ( ram_addr             ),
    .ram_din    ( ram_din              ),
    .ram_cs     ( ram_cs               ),
    .ram_we     ( ram_we               ),
    .ram_dsn    ( ram_dsn              ),
    .ram_ok     ( ram_ok               ),
    .ram_data   ( ram_data             ),
    .dout       ( sub_dout             ),
    .share_addr ( subshare_addr        ),
    .share_we   ( subshare_we          ),
    .share_data ( shared2subshare_data )
);

jtliblra_video u_video(
    .rst         ( rst              ),
    .clk         ( clk              ),
    .pxl_cen     ( pxl_cen          ),
    .flip        ( flip             ),
    .pal_bank    ( pal_bank         ),
    .gfx_en      ( gfx_en           ),
    .h           ( h                ),
    .v           (                  ),
    .vrender     ( vrender          ),
    .hinit       ( hinit            ),
    .vblank      ( vblank           ),
    .io_run      ( io_run           ),
    .bg_addr     ( bitmap_addr      ),
    .bg_cs       ( bitmap_cs        ),
    .bg_ok       ( bitmap_ok        ),
    .bg_data     ( bitmap_data      ),
    .tx_addr     ( txvid_addr       ),
    .tx_data     ( tx2txvid_data    ),
    .tile_addr   ( tiles_addr[11:1] ),
    .tile_cs     ( tiles_cs         ),
    .tile_ok     ( tiles_ok         ),
    .tile_data   ( tiles_data       ),
    .lookup_addr ( txlut_addr       ),
    .lookup_data ( txlut_data       ),
    .obj_color   ( obj_color        ),
    .rgb_addr    ( rgb_addr         ),
    .r_data      ( palr_data        ),
    .g_data      ( palg_data        ),
    .b_data      ( palb_data        ),
    .red         ( red              ),
    .green       ( green            ),
    .blue        ( blue             ),
    .LHBL        ( LHBL             ),
    .LVBL        ( LVBL             ),
    .HS          ( HS               ),
    .VS          ( VS               )
);

endmodule
