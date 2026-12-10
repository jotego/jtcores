/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

module jtsys1_game(
    `include "jtframe_game_ports.inc" // see $JTFRAME/hdl/inc/jtframe_game_ports.inc
);

wire [ 7:0] snd_latch, col_dout;
wire [ 8:0] vdump;
wire [17:0] mrom_addr;
wire [ 2:0] crp_sel;
wire [ 3:0] cpt_sel;
wire [ 1:0] bank_mode;
wire        sys1, pio, sn2_slow, dial_en, palram, mcu_en, gun, mjkey, twin;
wire [ 2:0] mj_row;
reg  [ 7:0] mj_keys;
wire [ 8:0] gun_x, gun_y;
wire        enc_en, opc_en, rowscr, vram_rel, vint, hinit, flip, blank, oram_cs, col_cs, col_we, plychg, pal_cpu,
            snd_nmi_n, snd_ack, mute;

assign main_addr  = mrom_addr;
assign dip_flip   = flip;
assign debug_view = { 6'd0, opc_en, enc_en };
assign ioctl_din  = 0;
`ifdef JTFRAME_LIGHTGUN
assign gun_x      = gun_1p_x;
assign gun_y      = gun_1p_y;
`else
assign gun_x      = 0;
assign gun_y      = 0;
`endif

// DakkoChan House mahjong key matrix (MAME's KEY0-KEY6, active low). Only
// START (row 4, bit 0) is connected for now. A mahjong keyboard would drive
// the other rows here
always @* begin
    mj_keys = 8'hff;
    case( mj_row )
        4: mj_keys[0] = cab_1p[0];
        default:;
    endcase
end

jtsys1_header u_header(
    .clk        ( clk       ),
    .header     ( header    ),
    .prog_we    ( prog_we   ),
    .prog_addr  ( prog_addr[3:0] ),
    .prog_data  ( prog_data ),
    .enc_en     ( enc_en    ),
    .opc_en     ( opc_en    ),
    .rowscr     ( rowscr    ),
    .crp_sel    ( crp_sel   ),
    .cpt_sel    ( cpt_sel   ),
    .sys1       ( sys1      ),
    .pio        ( pio       ),
    .bank_mode  ( bank_mode ),
    .sn2_slow   ( sn2_slow  ),
    .dial_en    ( dial_en   ),
    .palram     ( palram    ),
    .mcu        ( mcu_en    ),
    .gun        ( gun       ),
    .mjkey      ( mjkey     ),
    .twin       ( twin      )
);

jtsys1_main u_main(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen20      ( cen20     ),
    .enc_en     ( enc_en    ),
    .opc_en     ( opc_en    ),
    .crp_sel    ( crp_sel   ),
    .cpt_sel    ( cpt_sel   ),
    .sys1       ( sys1      ),
    .pio        ( pio       ),
    .bank_mode  ( bank_mode ),
    .dial_en    ( dial_en   ),
    .dial_x     ( dial_x    ),
    .dial_y     ( dial_y    ),
    .mcu_en     ( mcu_en    ),
    .gun        ( gun       ),
    .mjkey      ( mjkey     ),
    .twin       ( twin      ),
    .cen_mcu    ( cen8      ),
    .vint       ( vint      ),
    .vram_rel   ( vram_rel  ),
    .dip_pause  ( dip_pause ),

    .cab_1p     ( cab_1p    ),
    .coin       ( coin      ),
    .joystick1  ( joystick1[8:0] ),
    .joystick2  ( joystick2[8:0] ),
    .joyana_r1  ( joyana_r1 ),
    .joyana_r2  ( joyana_r2 ),
    .dip_test   ( dip_test  ),
    .service    ( service   ),
    .dipsw      ( dipsw[15:0] ),
    .gun_x      ( gun_x     ),
    .gun_y      ( gun_y     ),
    .mj_row     ( mj_row    ),
    .mj_keys    ( mj_keys   ),

    .rom_addr   ( mrom_addr ),
    .rom_cs     ( main_cs   ),
    .rom_data   ( main_data ),
    .rom_ok     ( main_ok   ),

    .mcu_rom_addr( mcu_rom_addr ),
    .mcu_rom_data( mcu_rom_data ),

    .key_addr   ( key_addr  ),
    .key_data   ( key_data  ),

    .main_addr  ( cpu_addr  ),
    .cpu_dout   ( cpu_dout  ),
    .ram_we     ( ram_we    ),
    .ram_dout   ( ram_dout  ),
    .oram_cs    ( oram_cs   ),
    .oram_we    ( oram_we   ),
    .oram_dout  ( oram_dout ),
    .pal_we     ( pal_we    ),
    .pal_dout   ( pal_dout  ),
    .vram_addr  ( vram_addr ),
    .vram_we    ( vram_we   ),
    .vram_dout  ( vram_dout ),

    .col_cs     ( col_cs    ),
    .col_we     ( col_we    ),
    .col_dout   ( col_dout  ),

    .flip       ( flip      ),
    .blank      ( blank     ),
    .plychg     ( plychg    ),
    .pal_cpu    ( pal_cpu   ),

    .snd_latch  ( snd_latch ),
    .snd_nmi_n  ( snd_nmi_n ),
    .snd_ack    ( snd_ack   ),
    .mute       ( mute      )
);

jtsys1_sound u_sound(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen4       ( cen4      ),
    .cen2       ( cen2      ),
    .sn2_slow   ( sn2_slow  ),
    .dip_pause  ( dip_pause ),
    .vdump      ( vdump     ),
    .hinit      ( hinit     ),

    .latch      ( snd_latch ),
    .nmi_n      ( snd_nmi_n ),
    .ack        ( snd_ack   ),
    .mute       ( mute      ),

    .rom_addr   ( snd_addr  ),
    .rom_cs     ( snd_cs    ),
    .rom_data   ( snd_data  ),
    .rom_ok     ( snd_ok    ),

    .psg1       ( psg1      ),
    .psg2       ( psg2      )
);

jtsys1_video u_video(
    .rst        ( rst       ),
    .clk        ( clk       ),

    .pxl2_cen   ( pxl2_cen  ),
    .pxl_cen    ( pxl_cen   ),
    .LHBL       ( LHBL      ),
    .LVBL       ( LVBL      ),
    .HS         ( HS        ),
    .VS         ( VS        ),
    .vram_rel   ( vram_rel  ),
    .vint       ( vint      ),
    .vdump      ( vdump     ),
    .hinit      ( hinit     ),

    .flip       ( flip      ),
    .rowscr     ( rowscr    ),
    .sys1       ( sys1      ),
    .palram     ( palram    ),
    .blank      ( blank     ),
    .plychg     ( plychg    ),
    .pal_cpu    ( pal_cpu   ),
    .pal_we     ( pal_we    ),
    .cpu_dout   ( cpu_dout  ),
    .obj_cpu    ( oram_cs   ),

    .col_addr   ( cpu_addr[11:0] ),
    .col_cs     ( col_cs    ),
    .col_we     ( col_we    ),
    .col_dout   ( col_dout  ),

    .vrd_addr   ( vrd_addr  ),
    .vrd_data   ( vrd_data  ),
    .ord_addr   ( ord_addr  ),
    .ord_data   ( ord_data  ),
    .ord_din    ( ord_din   ),
    .ord_we     ( ord_we    ),
    .prd_addr   ( prd_addr  ),
    .prd_data   ( prd_data  ),
    .cpal_addr  ( cpal_addr ),
    .rpal_data  ( rpal_data ),
    .gpal_data  ( gpal_data ),
    .bpal_data  ( bpal_data ),
    .lut_addr   ( lut_addr  ),
    .lut_data   ( lut_data  ),

    .fg_addr    ( fg_addr   ),
    .fg_cs      ( fg_cs     ),
    .fg_data    ( fg_data   ),
    .fg_ok      ( fg_ok     ),

    .bg_addr    ( bg_addr   ),
    .bg_cs      ( bg_cs     ),
    .bg_data    ( bg_data   ),
    .bg_ok      ( bg_ok     ),

    .obj_addr   ( obj_addr  ),
    .obj_cs     ( obj_cs    ),
    .obj_data   ( obj_data  ),
    .obj_ok     ( obj_ok    ),

    .red        ( red       ),
    .green      ( green     ),
    .blue       ( blue      ),
    .gfx_en     ( gfx_en    ),
    .debug_bus  ( debug_bus )
);

endmodule
