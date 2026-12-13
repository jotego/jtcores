/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_game(
    `include "jtframe_game_ports.inc"
);

wire [15:0] cpu_addr;
wire [ 7:0] cpu_data;
wire [ 1:0] mailbox_addr;
wire [ 7:0] mailbox_q;
wire        mailbox_we;
wire [ 4:0] bg0_bank, bg1_bank;
wire [ 7:0] bg0_scroll, bg1_scroll, layer_ctrl;
wire [ 1:0] text_bank;
wire        spcpostn;

wire [ 4:0] spc_bg1_bank = bg1_bank >= 5'd24 ? bg1_bank - 5'd24 :
                          bg1_bank >= 5'd12 ? bg1_bank - 5'd12 : bg1_bank;
wire [ 4:0] rom_bg0_bank = spcpostn && bg0_bank >= 5'd24 ? bg0_bank - 5'd24 : bg0_bank;
wire [ 4:0] rom_bg1_bank = spcpostn ?
                          (spc_bg1_bank < 5'd4 ? {3'b110, spc_bg1_bank[1:0]} : spc_bg1_bank) :
                          bg1_bank;

jtangelk_header u_header(
    .clk       ( clk            ),
    .header    ( header         ),
    .prog_we   ( prog_we        ),
    .prog_addr ( prog_addr[2:0] ),
    .prog_data ( prog_data      ),
    .spcpostn  ( spcpostn       )
);

assign workram_addr = cpu_addr[12:0];
assign vram_addr    = cpu_addr[11:0];
assign sprram_addr  = cpu_addr[7:0];
assign palram_addr  = cpu_addr[7:0];
assign palext_addr  = cpu_addr[7:0];
assign workram_din  = cpu_data;
assign vram_din     = cpu_data;
assign sprram_din   = cpu_data;
assign palram_din   = cpu_data;
assign palext_din   = cpu_data;
assign debug_view   = layer_ctrl;

function [7:0] cabinet_sticks(input [7:0] joy, input [15:0] analog);
    reg signed [7:0] analog_x, analog_y;
    reg [3:0] right_stick;
    begin
        analog_x = analog[7:0];
        analog_y = analog[15:8];
        right_stick = {analog_x <= 8'sd32, analog_x >= -8'sd32,
                       analog_y <= 8'sd32, analog_y >= -8'sd32};
        cabinet_sticks = {joy[0], joy[1], joy[2], joy[3], right_stick & joy[7:4]};
    end
endfunction

wire [7:0] cabinet = {dip_test & dipsw[23], 2'b11, cab_1p[1:0], service, coin[1:0]};

function [7:0] space_controls(input [5:0] joy);
    space_controls = {2'b11, joy[5:4], joy[0], joy[1], joy[2], joy[3]};
endfunction

wire [7:0] stick1 = spcpostn ? space_controls(joystick1[5:0]) : cabinet_sticks(joystick1, joyana_r1);
wire [7:0] stick2 = spcpostn ? space_controls(joystick2[5:0]) : cabinet_sticks(joystick2, joyana_r2);

`ifdef NOMAIN
assign {cpu_addr, cpu_data, mailbox_addr, mailbox_we} = 0;
assign {main_addr, main_cs, workram_we, vram_we, sprram_we, palram_we, palext_we} = 0;

jtangelk_video_mmr #(
    .SIMFILE    ( "mmr.bin"  )
) u_scene(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .cs         ( 1'b0       ),
    .addr       ( 3'd0       ),
    .rnw        ( 1'b1       ),
    .din        ( 8'd0       ),
    .bg0_bank   ( bg0_bank   ),
    .bg0_scroll ( bg0_scroll ),
    .bg1_bank   ( bg1_bank   ),
    .bg1_scroll ( bg1_scroll ),
    .text_bank  ( text_bank  ),
    .layer_ctrl ( layer_ctrl ),
    .ioctl_addr ( 3'd0       ),
    .ioctl_din  (            ),
    .debug_bus  ( 8'd0       ),
    .st_dout    (            )
);
`else
jtangelk_main u_main(
    .rst            ( rst          ),
    .clk            ( clk          ),
    .cen            ( cen_main     ),
    .pause_n        ( dip_pause    ),
    .lvbl           ( LVBL         ),
    .spcpostn       ( spcpostn     ),
    .dip_a          ( dipsw[7:0]   ),
    .dip_b          ( dipsw[15:8]  ),
    .cabinet        ( cabinet      ),
    .stick1         ( stick1       ),
    .stick2         ( stick2       ),
    .rom_addr       ( main_addr    ),
    .rom_cs         ( main_cs      ),
    .rom_data       ( main_data    ),
    .rom_ok         ( main_ok      ),
    .addr           ( cpu_addr     ),
    .dout           ( cpu_data     ),
    .work_q         ( workram_dout ),
    .vram_q         ( vram_dout    ),
    .sprite_q       ( sprram_dout  ),
    .palette_q      ( palram_dout  ),
    .palette_ext_q  ( palext_dout  ),
    .work_we        ( workram_we   ),
    .vram_we        ( vram_we      ),
    .sprite_we      ( sprram_we    ),
    .palette_we     ( palram_we    ),
    .palette_ext_we ( palext_we    ),
    .mailbox_addr   ( mailbox_addr ),
    .mailbox_we     ( mailbox_we   ),
    .mailbox_q      ( mailbox_q    ),
    .bg0_bank       ( bg0_bank     ),
    .bg1_bank       ( bg1_bank     ),
    .bg0_scroll     ( bg0_scroll   ),
    .bg1_scroll     ( bg1_scroll   ),
    .text_bank      ( text_bank    ),
    .layer_ctrl     ( layer_ctrl   )
);
`endif

`ifdef NOSOUND
assign {snd_addr, snd_cs, sndram_addr, sndram_din, sndram_we, mailbox_q} = 0;
assign {psg0, psg1, fm0, fm1} = 0;
`else
jtangelk_snd u_sound(
    .rst            ( rst          ),
    .clk            ( clk          ),
    .cen            ( cen_sound    ),
    .pause_n        ( dip_pause    ),
    .rom_addr       ( snd_addr     ),
    .rom_cs         ( snd_cs       ),
    .rom_data       ( snd_data     ),
    .rom_ok         ( snd_ok       ),
    .ram_addr       ( sndram_addr  ),
    .dout           ( sndram_din   ),
    .ram_data       ( sndram_dout  ),
    .ram_we         ( sndram_we    ),
    .main_mail_addr ( mailbox_addr ),
    .main_mail_data ( cpu_data     ),
    .main_mail_we   ( mailbox_we   ),
    .main_mail_q    ( mailbox_q    ),
    .psg0           ( psg0         ),
    .psg1           ( psg1         ),
    .fm0            ( fm0          ),
    .fm1            ( fm1          )
);
`endif

jtangelk_video u_video(
    .rst         ( rst                   ),
    .clk         ( clk                   ),
    .pxl_cen     ( pxl_cen               ),
    .flip        ( ~dip_flip             ),
    .gfx_en      ( gfx_en                ),
    .bg0_bank    ( rom_bg0_bank          ),
    .bg1_bank    ( rom_bg1_bank          ),
    .bg0_scroll  ( bg0_scroll            ),
    .bg1_scroll  ( bg1_scroll            ),
    .layer_ctrl  ( layer_ctrl            ),
    .text_bank   ( text_bank             ),
    .vram_addr   ( vfetch_addr           ),
    .vram_data   ( vram2vfetch_data      ),
    .sprite_addr ( sfetch_addr           ),
    .sprite_data ( sprram2sfetch_data    ),
    .pal_index   ( pal_index             ),
    .pal_low     ( palram2pfetch_data    ),
    .pal_high    ( palext2pextfetch_data ),
    .text_addr   ( text_addr             ),
    .bg0_addr    ( bg0_addr              ),
    .bg1_addr    ( bg1_addr              ),
    .obj_addr    ( obj_addr              ),
    .text_data   ( text_data             ),
    .bg0_data    ( bg0_data              ),
    .bg1_data    ( bg1_data              ),
    .obj_data    ( obj_data              ),
    .text_ok     ( text_ok               ),
    .bg0_ok      ( bg0_ok                ),
    .bg1_ok      ( bg1_ok                ),
    .obj_ok      ( obj_ok                ),
    .text_cs     ( text_cs               ),
    .bg0_cs      ( bg0_cs                ),
    .bg1_cs      ( bg1_cs                ),
    .obj_cs      ( obj_cs                ),
    .red         ( red                   ),
    .green       ( green                 ),
    .blue        ( blue                  ),
    .hs          ( HS                    ),
    .vs          ( VS                    ),
    .lhbl        ( LHBL                  ),
    .lvbl        ( LVBL                  )
);

endmodule
