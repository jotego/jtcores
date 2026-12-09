/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtdietgo_game(
    `include "jtframe_game_ports.inc"
);

wire [23:1] cpu_addr;
wire [ 1:0] cpu_we, cpu_dsn;
wire        cpu_rnw, work_cs, sprite_cs, pal_cs, prot_cs;
wire        obj_copy, obj_busy;
wire [ 9:0] oram_addr;
wire [15:0] oram_dout;
wire        ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs;
wire [15:0] pal_read, prot_data;
wire [ 7:0] latch_data;
wire        latch_we;
wire [12:0] prot_addr;
wire [ 7:0] pf1_pxl, pf2_pxl, obj_pxl;
wire        pf2_enabled, preLHBL, preLVBL, preHS, preVS;
wire        tile1_cs, tile2_cs, tile1_ok, tile2_ok;
wire [21:2] tile1_addr, tile2_addr;
wire [31:0] tile1_data, tile2_data;
wire [10:0] tile1_key_addr, tile2_key_addr, tile1_phys, tile2_phys;
wire [31:0] tile1_plain, tile2_plain;

assign debug_view = 8'd0;
assign cpu_we = cpu_rnw ? 2'b00 : ~cpu_dsn;
assign prot_addr = {3'b0, cpu_addr[5], cpu_addr[6], cpu_addr[4], cpu_addr[7], cpu_addr[3],
                          cpu_addr[8], cpu_addr[2], cpu_addr[9], cpu_addr[1], cpu_addr[10]};
assign work_addr = cpu_addr[15:1];
assign work_din = cpu_dout;
assign work_we = {2{work_cs}} & cpu_we;
assign oramcpu_addr = cpu_addr[10:1];
assign oramcpu_we = {2{sprite_cs && !obj_busy}} & cpu_we;
assign palhicpu_addr = cpu_addr[11:2];
assign pallocpu_addr = cpu_addr[11:2];
assign palhicpu_we = {2{pal_cs && !cpu_addr[1]}} & cpu_we;
assign pallocpu_we = {2{pal_cs &&  cpu_addr[1]}} & cpu_we;
assign pal_read = cpu_addr[1] ? pallo2pallocpu_data : palhi2palhicpu_data;
assign oki_addr[18] = 1'b0;

`ifndef NOMAIN
jtdietgo_main u_main(
    .rst         ( rst          ),
    .clk         ( clk          ),
    .LVBL        ( preLVBL      ),
    .dip_pause   ( dip_pause    ),
    .addr        ( cpu_addr     ),
    .dout        ( cpu_dout     ),
    .dsn         ( cpu_dsn      ),
    .rnw         ( cpu_rnw      ),
    .rom_addr    ( main_addr    ),
    .rom_cs      ( main_cs      ),
    .work_cs     ( work_cs      ),
    .sprite_cs   ( sprite_cs    ),
    .pal_cs      ( pal_cs       ),
    .prot_cs     ( prot_cs      ),
    .ctl_cs      ( ctl_cs       ),
    .pf1_cs      ( pf1_cs       ),
    .pf2_cs      ( pf2_cs       ),
    .rs1_cs      ( rs1_cs       ),
    .rs2_cs      ( rs2_cs       ),
    .obj_copy    ( obj_copy     ),
    .rom_data    ( main_data    ),
    .work_data   ( work_data    ),
    .sprite_data ( oramcpu_data ),
    .pal_data    ( pal_read     ),
    .prot_data   ( prot_data    ),
    .rom_ok      ( main_ok      ),
    .obj_busy    ( obj_busy     )
);

jtcninja_deco104 #(
    .THREE_BUTTONS ( 1       ),
    .SYSTEM_UPPER  ( 12'h000 )
) u_prot(
    .rst       ( rst         ),
    .clk       ( clk         ),
    .LVBL      ( preLVBL     ),
    .cs        ( prot_cs     ),
    .addr      ( prot_addr   ),
    .din       ( cpu_dout    ),
    .dout      ( prot_data   ),
    .rnw       ( cpu_rnw     ),
    .dsn       ( cpu_dsn     ),
    .joystick1 ( joystick1   ),
    .joystick2 ( joystick2   ),
    .cab_1p    ( cab_1p      ),
    .coin      ( coin        ),
    .service   ( service     ),
    .dip_test  ( dip_test    ),
    .dipsw     ( dipsw[15:0] ),
    .snd_latch ( latch_data  ),
    .snd_irq   ( latch_we    )
);

`else
assign {cpu_addr, cpu_dout} = 0;
assign cpu_rnw = 1'b1;
assign cpu_dsn = 2'b11;
assign {main_addr, main_cs, work_cs, sprite_cs, pal_cs, prot_cs} = 0;
assign {ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs, latch_data, latch_we} = 0;
assign obj_copy = 1'b0;
`endif

jtdeco_sprram u_sprram(
    .rst        ( rst         ),
    .clk        ( clk         ),
    .cen        ( 1'b1        ),
    .buffered   ( 1'b1        ),
    .start      ( obj_copy    ),
    .busy       ( obj_busy    ),
    .ram_addr   ( objram_addr ),
    .ram_data   ( objram_dout ),
    .video_addr ( oram_addr   ),
    .video_data ( oram_dout   )
);

`ifndef NOSOUND
assign oki_cs = 1'b1;

jtdietgo_snd u_snd(
    .rst        ( rst            ),
    .clk        ( clk            ),
    .cen_opm    ( cen_opm        ),
    .cen_oki    ( cen_oki        ),
    .latch_we   ( latch_we       ),
    .latch_data ( latch_data     ),
    .rom_cs     ( snd_cs         ),
    .rom_addr   ( snd_addr       ),
    .rom_data   ( snd_data       ),
    .rom_ok     ( snd_ok         ),
    .ram_we     ( sndram_we      ),
    .ram_addr   ( sndram_addr    ),
    .ram_din    ( sndram_din     ),
    .ram_data   ( sndram_dout    ),
    .oki_addr   ( oki_addr[17:0] ),
    .oki_data   ( oki_data       ),
    .oki_ok     ( oki_ok         ),
    .opm_l      ( opm_l          ),
    .opm_r      ( opm_r          ),
    .pcm        ( pcm            )
);

`else
assign {snd_cs,snd_addr,sndram_we,sndram_addr,sndram_din,oki_cs,oki_addr[17:0],opm_l,opm_r,pcm} = 0;
`endif

jtdietgo_video u_video(
    .rst         ( rst              ),
    .clk         ( clk              ),
    .pxl_cen     ( pxl_cen          ),
    .cpu_addr    ( cpu_addr[13:1]   ),
    .cpu_we      ( cpu_we           ),
    .cpu_dout    ( cpu_dout         ),
    .ctl_cs      ( ctl_cs           ),
    .pf1_cs      ( pf1_cs           ),
    .pf2_cs      ( pf2_cs           ),
    .rs_cs       ( rs1_cs || rs2_cs ),
    .sprite_addr ( oram_addr        ),
    .sprite_data ( oram_dout        ),
    .tile1_cs    ( tile1_cs         ),
    .tile2_cs    ( tile2_cs         ),
    .obj_cs      ( obj_cs           ),
    .obj_addr    ( obj_addr         ),
    .tile1_addr  ( tile1_addr       ),
    .tile2_addr  ( tile2_addr       ),
    .obj_data    ( obj_data         ),
    .tile1_data  ( tile1_data       ),
    .tile2_data  ( tile2_data       ),
    .obj_ok      ( obj_ok           ),
    .tile1_ok    ( tile1_ok         ),
    .tile2_ok    ( tile2_ok         ),
    .pf1_pxl     ( pf1_pxl          ),
    .pf2_pxl     ( pf2_pxl          ),
    .sprite_pxl  ( obj_pxl          ),
    .pf2_enabled ( pf2_enabled      ),
    .flip        ( dip_flip         ),
    .LHBL        ( preLHBL          ),
    .LVBL        ( preLVBL          ),
    .HS          ( preHS            ),
    .VS          ( preVS            )
);

jtdeco56 #(
    .WORDS ( 2 )
) u_deco56(
    .clk       ( clk            ),
    .logical1  ( tile1_key_addr ),
    .logical2  ( tile2_key_addr ),
    .din1      ( gfx1_data      ),
    .din2      ( gfx2_data      ),
    .physical1 ( tile1_phys     ),
    .physical2 ( tile2_phys     ),
    .dout1     ( tile1_plain    ),
    .dout2     ( tile2_plain    )
);

jtdeco56_rom #(
    .AW ( 18 )
) u_tile1_rom(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile1_cs         ),
    .addr           ( tile1_addr[19:2] ),
    .key_addr       ( tile1_key_addr   ),
    .physical_addr  ( tile1_phys       ),
    .decrypted_data ( tile1_plain      ),
    .data           ( tile1_data       ),
    .ok             ( tile1_ok         ),
    .sdr_cs         ( gfx1_cs          ),
    .sdr_addr       ( gfx1_addr        ),
    .sdr_data       ( gfx1_data        ),
    .sdr_ok         ( gfx1_ok          )
);

jtdeco56_rom #(
    .AW ( 18 )
) u_tile2_rom(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile2_cs         ),
    .addr           ( tile2_addr[19:2] ),
    .key_addr       ( tile2_key_addr   ),
    .physical_addr  ( tile2_phys       ),
    .decrypted_data ( tile2_plain      ),
    .data           ( tile2_data       ),
    .ok             ( tile2_ok         ),
    .sdr_cs         ( gfx2_cs          ),
    .sdr_addr       ( gfx2_addr        ),
    .sdr_data       ( gfx2_data        ),
    .sdr_ok         ( gfx2_ok          )
);

jtdietgo_colmix u_colmix(
    .clk         ( clk                     ),
    .pxl_cen     ( pxl_cen                 ),
    .preLHBL     ( preLHBL                 ),
    .preLVBL     ( preLVBL                 ),
    .preHS       ( preHS                   ),
    .preVS       ( preVS                   ),
    .pf2_enabled ( pf2_enabled             ),
    .pf1         ( pf1_pxl                 ),
    .pf2         ( pf2_pxl                 ),
    .sprite      ( obj_pxl                 ),
    .pal_addr    ( pal_addr                ),
    .pal_data    ( {palhi_dout,pallo_dout} ),
    .LHBL        ( LHBL                    ),
    .LVBL        ( LVBL                    ),
    .HS          ( HS                      ),
    .VS          ( VS                      ),
    .red         ( red                     ),
    .green       ( green                   ),
    .blue        ( blue                    )
);

endmodule
