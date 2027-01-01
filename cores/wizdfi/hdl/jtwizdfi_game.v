/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_game(
    `include "jtframe_game_ports.inc"
);

wire [23:1] cpu_addr;
wire [15:0] cpu_dout, prot_data, pal_cpu;
reg  [15:0] bus_data;
wire [ 1:0] cpu_dsn, cpu_we, ctl_cs, rs_cs, sprite_cs, sprite_copy, sprite_busy;
wire [ 3:0] pf_cs;
wire        cpu_rnw, work_cs, prot_cs, pal_cs, pal_copy, pal_busy, priority_we;
wire [15:0] pf1_cpu, pf2_cpu, pf3_cpu, pf4_cpu, rs_cpu;
wire [ 9:0] buf_addr1, buf_addr2;
wire [47:0] buf_data1, buf_data2;
wire [ 7:0] latch_data;
wire        latch_we;
wire [12:0] prot_addr;
wire [ 7:0] pf1, pf2, pf3, pf4;
wire [11:0] sprite1, sprite2;
wire        preLHBL, preLVBL, preHS, preVS, pf4_enabled;
wire [10:0] pal_addr;
wire [23:0] pal_data;
reg  [ 4:0] layer_priority;

assign debug_view = 8'd0;
assign cpu_we = cpu_rnw ? 2'b00 : ~cpu_dsn;
assign main_addr = cpu_addr[20:1];
assign work_addr = cpu_addr[23:16] == 8'hfd ? {3'b001, cpu_addr[13:1]} : cpu_addr[16:1];
assign work_din  = cpu_dout;
assign work_we   = {2{work_cs}} & cpu_we;
assign prot_addr = {3'b0, cpu_addr[1], cpu_addr[2], cpu_addr[3], cpu_addr[4], cpu_addr[5],
                         cpu_addr[6], cpu_addr[7], cpu_addr[8], cpu_addr[9], cpu_addr[10]};

assign objcpu1_addr = cpu_addr[10:1];
assign objcpu2_addr = cpu_addr[10:1];
assign objcpu1_dout = cpu_dout;
assign objcpu2_dout = cpu_dout;
assign objcpu1_we   = {2{sprite_cs[0] && !sprite_busy[0]}} & cpu_we;
assign objcpu2_we   = {2{sprite_cs[1] && !sprite_busy[1]}} & cpu_we;

assign oki1_addr[19] = 1'b0;
assign oki1_cs = 1'b1;
assign oki2_cs = 1'b1;

always @* begin
    case (1'b1)
        main_cs:      bus_data = main_data;
        work_cs:      bus_data = work_dout;
        prot_cs:      bus_data = prot_data;
        pal_cs:       bus_data = pal_cpu;
        sprite_cs[0]: bus_data = objram12objcpu1_data;
        sprite_cs[1]: bus_data = objram22objcpu2_data;
        pf_cs[0]:     bus_data = pf1_cpu;
        pf_cs[1]:     bus_data = pf2_cpu;
        pf_cs[2]:     bus_data = pf3_cpu;
        pf_cs[3]:     bus_data = pf4_cpu;
        |rs_cs:       bus_data = rs_cpu;
        default:      bus_data = 16'hffff;
    endcase
end

always @(posedge clk) begin
    if (rst) layer_priority <= 0;
    else if (priority_we && cpu_we[0]) layer_priority <= cpu_dout[4:0];
end

jtwizdfi_main u_main(
    .rst         ( rst         ),
    .clk         ( clk         ),
    .LVBL        ( preLVBL     ),
    .dip_pause   ( dip_pause   ),
    .addr        ( cpu_addr    ),
    .dout        ( cpu_dout    ),
    .dsn         ( cpu_dsn     ),
    .rnw         ( cpu_rnw     ),
    .rom_cs      ( main_cs     ),
    .work_cs     ( work_cs     ),
    .prot_cs     ( prot_cs     ),
    .pal_cs      ( pal_cs      ),
    .pal_copy    ( pal_copy    ),
    .priority_we ( priority_we ),
    .ctl_cs      ( ctl_cs      ),
    .rs_cs       ( rs_cs       ),
    .obj_cs      ( sprite_cs   ),
    .obj_copy    ( sprite_copy ),
    .pf_cs       ( pf_cs       ),
    .bus_data    ( bus_data    ),
    .rom_ok      ( main_ok     ),
    .pal_busy    ( pal_busy    ),
    .obj_busy    ( sprite_busy )
);

jtcninja_deco104 #(
    .USE_MAGIC    ( 0       ),
    .SYSTEM_UPPER ( 12'h000 )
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

wire sprite_publish = preVS && !(|sprite_busy) && !(|sprite_copy);

jtwizdfi_objsnap u_sprite_buffer1(
    .rst        ( rst              ),
    .clk        ( clk              ),
    .start      ( sprite_copy[0]   ),
    .publish    ( sprite_publish   ),
    .busy       ( sprite_busy[0]   ),
    .ram_addr   ( objram1_addr     ),
    .ram_data   ( objram1_dout     ),
    .video_slot ( buf_addr1[9:2]   ),
    .video_data ( buf_data1        )
);

jtwizdfi_objsnap u_sprite_buffer2(
    .rst        ( rst              ),
    .clk        ( clk              ),
    .start      ( sprite_copy[1]   ),
    .publish    ( sprite_publish   ),
    .busy       ( sprite_busy[1]   ),
    .ram_addr   ( objram2_addr     ),
    .ram_data   ( objram2_dout     ),
    .video_slot ( buf_addr2[9:2]   ),
    .video_data ( buf_data2        )
);

jtwizdfi_palette u_palette(
    .rst      ( rst                  ),
    .clk      ( clk                  ),
    .cpu_addr ( cpu_addr[12:1]       ),
    .cpu_din  ( cpu_dout             ),
    .cpu_we   ( {2{pal_cs}} & cpu_we ),
    .cpu_dout ( pal_cpu              ),
    .start    ( pal_copy             ),
    .busy     ( pal_busy             ),
    .pal_addr ( pal_addr             ),
    .pal_data ( pal_data             )
);

jtwizdfi_video u_video(
    .rst           ( rst            ),
    .clk           ( clk            ),
    .pxl_cen       ( pxl_cen        ),
    .cpu_addr      ( cpu_addr[12:1] ),
    .cpu_dout      ( cpu_dout       ),
    .cpu_we        ( cpu_we         ),
    .ctl_cs        ( ctl_cs         ),
    .rs_cs         ( rs_cs          ),
    .pf_cs         ( pf_cs          ),
    .pf1_cpu       ( pf1_cpu        ),
    .pf2_cpu       ( pf2_cpu        ),
    .pf3_cpu       ( pf3_cpu        ),
    .pf4_cpu       ( pf4_cpu        ),
    .rs_cpu        ( rs_cpu         ),
    .obj1_ram_addr ( buf_addr1      ),
    .obj2_ram_addr ( buf_addr2      ),
    .obj1_ram_data ( buf_data1      ),
    .obj2_ram_data ( buf_data2      ),
    .gfx1_cs       ( gfx1_cs        ),
    .gfx1_addr     ( gfx1_addr      ),
    .gfx1_data     ( gfx1_data      ),
    .gfx1_ok       ( gfx1_ok        ),
    .gfx2_cs       ( gfx2_cs        ),
    .gfx2_addr     ( gfx2_addr      ),
    .gfx2_data     ( gfx2_data      ),
    .gfx2_ok       ( gfx2_ok        ),
    .gfx3_cs       ( gfx3_cs        ),
    .gfx3_addr     ( gfx3_addr      ),
    .gfx3_data     ( gfx3_data      ),
    .gfx3_ok       ( gfx3_ok        ),
    .gfx4_cs       ( gfx4_cs        ),
    .gfx4_addr     ( gfx4_addr      ),
    .gfx4_data     ( gfx4_data      ),
    .gfx4_ok       ( gfx4_ok        ),
    .obj1_cs       ( obj1_cs        ),
    .obj1_addr     ( obj1_addr      ),
    .obj1_data     ( obj1_data      ),
    .obj1_ok       ( obj1_ok        ),
    .obj2_cs       ( obj2_cs        ),
    .obj2_addr     ( obj2_addr      ),
    .obj2_data     ( obj2_data      ),
    .obj2_ok       ( obj2_ok        ),
    .pf1           ( pf1            ),
    .pf2           ( pf2            ),
    .pf3           ( pf3            ),
    .pf4           ( pf4            ),
    .sprite1       ( sprite1        ),
    .sprite2       ( sprite2        ),
    .pf4_enabled   ( pf4_enabled    ),
    .flip          ( dip_flip       ),
    .LHBL          ( preLHBL        ),
    .LVBL          ( preLVBL        ),
    .HS            ( preHS          ),
    .VS            ( preVS          )
);

jtwizdfi_colmix u_mix(
    .rst         ( rst             ),
    .clk         ( clk             ),
    .pxl_cen     ( pxl_cen         ),
    .preLHBL     ( preLHBL         ),
    .preLVBL     ( preLVBL         ),
    .preHS       ( preHS           ),
    .preVS       ( preVS           ),
    .pf1         ( pf1             ),
    .pf2         ( pf2             ),
    .pf3         ( pf3             ),
    .pf4         ( pf4             ),
    .obj1        ( sprite1         ),
    .obj2        ( sprite2         ),
    .pf4_enabled ( pf4_enabled     ),
    .pf3_alpha   ( &layer_priority ),
    .pal_addr    ( pal_addr        ),
    .pal_data    ( pal_data        ),
    .LHBL        ( LHBL            ),
    .LVBL        ( LVBL            ),
    .HS          ( HS              ),
    .VS          ( VS              ),
    .red         ( red             ),
    .green       ( green           ),
    .blue        ( blue            )
);

`ifdef NOSOUND
assign {snd_cs, snd_addr, sndram_we, sndram_addr, sndram_din} = 0;
assign {oki1_addr[18:0], oki2_addr, opm_l, opm_r, pcm1, pcm2} = 0;
`else
jtwizdfi_snd u_snd(
    .rst        ( rst             ),
    .clk        ( clk             ),
    .cen_huc    ( cen_huc         ),
    .cen_opm    ( cen_opm         ),
    .cen_oki1   ( cen_oki1        ),
    .cen_oki2   ( cen_oki2        ),
    .latch_we   ( latch_we        ),
    .latch_data ( latch_data      ),
    .rom_cs     ( snd_cs          ),
    .rom_addr   ( snd_addr        ),
    .rom_data   ( snd_data        ),
    .rom_ok     ( snd_ok          ),
    .ram_we     ( sndram_we       ),
    .ram_addr   ( sndram_addr     ),
    .ram_din    ( sndram_din      ),
    .ram_data   ( sndram_dout     ),
    .oki1_addr  ( oki1_addr[18:0] ),
    .oki1_data  ( oki1_data       ),
    .oki1_ok    ( oki1_ok         ),
    .oki2_addr  ( oki2_addr       ),
    .oki2_data  ( oki2_data       ),
    .oki2_ok    ( oki2_ok         ),
    .opm_l      ( opm_l           ),
    .opm_r      ( opm_r           ),
    .pcm1       ( pcm1            ),
    .pcm2       ( pcm2            )
);

`endif

endmodule
