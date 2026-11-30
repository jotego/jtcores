/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_game(
    `include "jtframe_game_ports.inc"
);

wire [ 1:0] board, cpu_we;
wire [23:1] cpu_addr;
wire [15:0] ctl_data;
wire work_cs, oram_cs, pal_cs, ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs, latch_we;
wire [10:0] rs1_rd, rs2_rd;
wire [ 7:0] pf1_pxl, pf2_pxl, obj_pxl;
wire pf2_enabled, preLHBL, preLVBL;
wire tile1_cs, tile2_cs, tile1_ok, tile2_ok;
wire [19:2] tile1_addr, tile2_addr;
wire [31:0] tile1_data, tile2_data;
wire [10:0] tile1_key_addr, tile2_key_addr, tile1_phys, tile2_phys;
wire [ 3:0] tile1_xor, tile2_xor;
wire [ 2:0] tile1_swap, tile2_swap;

wire tumble = board == 2'd0;

assign debug_view = {6'd0, board};
assign main_addr  = cpu_addr[18:1];
assign work_addr  = cpu_addr[13:1];
assign work_din   = cpu_dout;
assign work_we    = {2{work_cs}} & cpu_we;
assign pf1cpu_addr = cpu_addr[12:1];
assign pf2cpu_addr = cpu_addr[12:1];
assign rs1cpu_addr = cpu_addr[10:1];
assign rs2cpu_addr = cpu_addr[10:1];
assign oramcpu_addr = cpu_addr[10:1];
assign palcpu_addr  = cpu_addr[10:1];
assign pf1cpu_we = {2{pf1_cs}} & cpu_we;
assign pf2cpu_we = {2{pf2_cs}} & cpu_we;
assign rs1cpu_we = {2{rs1_cs}} & cpu_we;
assign rs2cpu_we = {2{rs2_cs}} & cpu_we;
assign oramcpu_we = {2{oram_cs}} & cpu_we;
assign palcpu_we  = {2{pal_cs}} & cpu_we;
assign rs1_addr = rs1_rd[9:0];
assign rs2_addr = rs2_rd[9:0];
`ifdef NOSOUND
assign oki_cs = 1'b0;
`else
assign oki_cs = 1'b1;
`endif
jttmblpp_header u_header(
    .clk       ( clk            ),
    .header    ( header         ),
    .prog_we   ( prog_we        ),
    .prog_addr ( prog_addr[3:0] ),
    .prog_data ( prog_data      ),
    .board     ( board          )
);

`ifndef NOMAIN
jttmblpp_main u_main(
    .rst         ( rst          ),
    .clk         ( clk          ),
    .LVBL        ( preLVBL      ),
    .dip_pause   ( dip_pause    ),
    .board       ( board        ),
    .joystick1   ( joystick1    ),
    .joystick2   ( joystick2    ),
    .start       ( cab_1p[1:0]  ),
    .coin        ( coin[1:0]    ),
    .service     ( service      ),
    .dips        ( dipsw[15:0]  ),
    .addr        ( cpu_addr     ),
    .dout        ( cpu_dout     ),
    .we          ( cpu_we       ),
    .rom_cs      ( main_cs      ),
    .work_cs     ( work_cs      ),
    .sprite_cs   ( oram_cs      ),
    .pal_cs      ( pal_cs       ),
    .ctl_cs      ( ctl_cs       ),
    .pf1_cs      ( pf1_cs       ),
    .pf2_cs      ( pf2_cs       ),
    .rs1_cs      ( rs1_cs       ),
    .rs2_cs      ( rs2_cs       ),
    .snd_we      ( latch_we     ),
    .rom_data    ( main_data    ),
    .work_data   ( work_dout    ),
    .sprite_data ( oramcpu_data ),
    .pal_data    ( palcpu_data  ),
    .ctl_data    ( ctl_data     ),
    .pf1_data    ( pf1cpu_data  ),
    .pf2_data    ( pf2cpu_data  ),
    .rs1_data    ( rs1cpu_data  ),
    .rs2_data    ( rs2cpu_data  ),
    .rom_ok      ( main_ok      )
);
`else
assign cpu_addr = 0;
assign cpu_dout = 0;
assign cpu_we   = 0;
assign { main_cs, work_cs, oram_cs, pal_cs, ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs, latch_we } = 0;
`endif

`ifndef NOSOUND
jttmblpp_snd u_snd(
    .rst        ( rst                                      ),
    .clk        ( clk                                      ),
    .cen_opm    ( cen_opm                                  ),
    .cen_oki    ( tumble ? cen_oki_tumble : cen_oki_burger ),
    .latch_we   ( latch_we                                 ),
    .latch_data ( cpu_dout[7:0]                            ),
    .rom_cs     ( snd_cs                                   ),
    .rom_addr   ( snd_addr                                 ),
    .rom_data   ( snd_data                                 ),
    .rom_ok     ( snd_ok                                   ),
    .ram_we     ( sndram_we                                ),
    .ram_addr   ( sndram_addr                              ),
    .ram_din    ( sndram_din                               ),
    .ram_data   ( sndram_dout                              ),
    .oki_addr   ( oki_addr                                 ),
    .oki_data   ( oki_data                                 ),
    .oki_ok     ( oki_ok                                   ),
    .opm_l      ( opm_l                                    ),
    .opm_r      ( opm_r                                    ),
    .pcm        ( pcm                                      )
);
`else
assign { snd_cs, snd_addr, sndram_we, sndram_addr, sndram_din, oki_addr, opm_l, opm_r, pcm } = 0;
`endif

jttmblpp_video u_video(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .pxl_cen       ( pxl_cen       ),
    .shifted       ( board != 2'd1 ),
    .ctl_cs        ( ctl_cs        ),
    .ctl_addr      ( cpu_addr[3:1] ),
    .ctl_we        ( cpu_we        ),
    .ctl_din       ( cpu_dout      ),
    .ctl_dout      ( ctl_data      ),
    .pf1_addr      ( pf1_addr      ),
    .pf2_addr      ( pf2_addr      ),
    .pf1_data      ( pf1_dout      ),
    .pf2_data      ( pf2_dout      ),
    .rs1_addr      ( rs1_rd        ),
    .rs2_addr      ( rs2_rd        ),
    .rs1_data      ( rs1_dout      ),
    .rs2_data      ( rs2_dout      ),
    .sprite_addr   ( oram_addr     ),
    .sprite_data   ( oram_dout     ),
    .tile1_cs      ( tile1_cs      ),
    .tile2_cs      ( tile2_cs      ),
    .obj_cs        ( obj_cs        ),
    .obj_addr      ( obj_addr      ),
    .tile1_addr    ( tile1_addr    ),
    .tile2_addr    ( tile2_addr    ),
    .obj_data      ( obj_data      ),
    .tile1_data    ( tile1_data    ),
    .tile2_data    ( tile2_data    ),
    .obj_ok        ( obj_ok        ),
    .tile1_ok      ( tile1_ok      ),
    .tile2_ok      ( tile2_ok      ),
    .pf1_pxl       ( pf1_pxl       ),
    .pf2_pxl       ( pf2_pxl       ),
    .sprite_pxl    ( obj_pxl       ),
    .pf2_enabled   ( pf2_enabled   ),
    .flip          ( dip_flip      ),
    .LHBL          ( preLHBL       ),
    .LVBL          ( preLVBL       ),
    .HS            ( HS            ),
    .VS            ( VS            )
);

jttmblpp_tile_keys u_keys(
    .clk       ( clk            ),
    .logical1  ( tile1_key_addr ),
    .logical2  ( tile2_key_addr ),
    .physical1 ( tile1_phys     ),
    .physical2 ( tile2_phys     ),
    .xor1      ( tile1_xor      ),
    .xor2      ( tile2_xor      ),
    .swap1     ( tile1_swap     ),
    .swap2     ( tile2_swap     )
);

jttmblpp_tile_rom u_tile1_rom(
    .rst           ( rst                ),
    .clk           ( clk                ),
    .encrypted     ( tumble             ),
    .cs            ( tile1_cs           ),
    .addr          ( tile1_addr[18:2]   ),
    .key_addr      ( tile1_key_addr     ),
    .physical_addr ( tile1_phys         ),
    .xor_key       ( tile1_xor          ),
    .swap_key      ( tile1_swap         ),
    .data          ( tile1_data         ),
    .ok            ( tile1_ok           ),
    .sdr_cs        ( gfx1_cs            ),
    .sdr_addr      ( gfx1_addr          ),
    .sdr_data      ( gfx1_data          ),
    .sdr_ok        ( gfx1_ok            )
);

jttmblpp_tile_rom u_tile2_rom(
    .rst           ( rst                ),
    .clk           ( clk                ),
    .encrypted     ( tumble             ),
    .cs            ( tile2_cs           ),
    .addr          ( tile2_addr[18:2]   ),
    .key_addr      ( tile2_key_addr     ),
    .physical_addr ( tile2_phys         ),
    .xor_key       ( tile2_xor          ),
    .swap_key      ( tile2_swap         ),
    .data          ( tile2_data         ),
    .ok            ( tile2_ok           ),
    .sdr_cs        ( gfx2_cs            ),
    .sdr_addr      ( gfx2_addr          ),
    .sdr_data      ( gfx2_data          ),
    .sdr_ok        ( gfx2_ok            )
);

jttmblpp_colmix u_colmix(
    .clk         ( clk         ),
    .pxl_cen     ( pxl_cen     ),
    .tumble      ( tumble      ),
    .LHBL_in     ( preLHBL     ),
    .LVBL_in     ( preLVBL     ),
    .pf2_enabled ( pf2_enabled ),
    .pf1         ( pf1_pxl     ),
    .pf2         ( pf2_pxl     ),
    .sprite      ( obj_pxl     ),
    .pal_addr    ( pal_addr    ),
    .pal_data    ( pal_dout    ),
    .LHBL        ( LHBL        ),
    .LVBL        ( LVBL        ),
    .red         ( red         ),
    .green       ( green       ),
    .blue        ( blue        )
);


endmodule
