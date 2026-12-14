/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtbackfi_video(
    input             rst, clk, pxl_cen, right,
    input      [12:2] cpu_addr,
    input      [15:0] cpu_data,
    input      [ 1:0] dsn,
    input             cpu_write,
    input      [ 1:0] control_select,
    input      [ 3:0] tile_select, row_select,
    output     [15:0] cpu_q,
    input      [31:0] prio_l, prio_r,
    output     [10:0] pal_rd,
    input      [15:0] pal_data,
    input             objl_latch, objr_latch,
    output     [10:0] ramobjl_rd, ramobjr_rd,
    input      [15:0] ramobjl_q, ramobjr_q,
    output            tile1l_cs,
    output     [21:2] tile1l_addr,
    input      [31:0] tile1l_data,
    input             tile1l_ok,
    output            tile1r_cs,
    output     [21:2] tile1r_addr,
    input      [31:0] tile1r_data,
    input             tile1r_ok,
    output            tile2l_cs,
    output     [19:2] tile2l_addr,
    input      [31:0] tile2l_data,
    input             tile2l_ok,
    output            tile2r_cs,
    output     [19:2] tile2r_addr,
    input      [31:0] tile2r_data,
    input             tile2r_ok,
    output            obj_cs,
    output     [21:2] obj_addr,
    input      [31:0] obj_data,
    input             obj_ok,
    output            LHBL, LVBL, HS, VS,
    output     [ 7:0] red, green, blue
);

localparam [8:0] HLAST = 9'd447, HBLANK_START = 9'd319;
localparam [8:0] VB_START = 9'd247, VB_END = 9'd7;
wire [8:0] h, v, vrender1;
reg  [8:0] sprite_v;
reg        right_active, lvbl_l, sprite_frame;
wire [1:0] render_en = {right_active, !right_active};
wire [8:0] sprite_h = h >= HLAST-9'd1 ? h-(HLAST-9'd1) : h+9'd2;
wire [1:0] mask = ~dsn;
wire [15:0] ctrl1, ctrl2, row1, row2, pf1, pf2, pf3, pf4;
wire [7:0] pf1_pixel, pf2_pixel, pf3_pixel, pf4_pixel;
wire [11:0] left_sprite, right_sprite;
wire [10:0] left_scan, right_scan;
wire [47:0] left_entry, right_entry;
wire        left_valid, right_valid;
wire        sprite_publish = pxl_cen && h==HBLANK_START && (vrender1<=VB_END+9'd1 || vrender1>VB_START);
wire [21:2] objl_addr, objr_addr;
wire [31:0] objl_data, objr_data;
wire        objl_cs, objr_cs, objl_ok, objr_ok;

always @(posedge clk) begin
    lvbl_l <= LVBL;
    if (rst) begin
        sprite_v     <= 0;
        right_active <= right;
        sprite_frame <= 0;
    end else begin
        if (pxl_cen && h==HBLANK_START) sprite_v <= vrender1;
        if (lvbl_l && !LVBL) begin
            right_active <= right;
            sprite_frame <= ~sprite_frame;
        end
    end
end

assign cpu_q = control_select[0] ? ctrl1 : control_select[1] ? ctrl2 :
               |row_select[1:0] ? row1 : |row_select[3:2] ? row2 :
               tile_select[0] ? pf1 : tile_select[1] ? pf2 : tile_select[2] ? pf3 : pf4;

jtframe_vtimer #(
    .VB_START ( VB_START     ),
    .VB_END   ( VB_END       ),
    .VCNT_END ( 9'd259       ),
    .VS_START ( 9'd250       ),
    .HB_START ( HBLANK_START ),
    .HB_END   ( HLAST        ),
    .HS_START ( 9'd369       ),
    .HINIT    ( HBLANK_START )
) u_timer(
    .clk      ( clk      ),
    .pxl_cen  ( pxl_cen  ),
    .vdump    ( v        ),
    .vrender  (          ),
    .vrender1 ( vrender1 ),
    .H        ( h        ),
    .Hinit    (          ),
    .Vinit    (          ),
    .LHBL     ( LHBL     ),
    .LVBL     ( LVBL     ),
    .HS       ( HS       ),
    .VS       ( VS       )
);

`ifdef SIMSCENE
localparam PF1_SIM="tile1l.bin", PF2_SIM="tile1r.bin", PF3_SIM="tile2l.bin", PF4_SIM="tile2r.bin",
           RS1_SIM="rows1.bin", RS2_SIM="rows2.bin", CTRL_SIM="rest.bin";
wire flash_visible;
wire latch_left = 1'b1, latch_right = 1'b1;
jtbackfi_scene_mmr #(
    .SEEK ( 40 )
) u_scene(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .cs            ( 1'b0          ),
    .addr          ( 1'b0          ),
    .rnw           ( 1'b1          ),
    .din           ( 16'd0         ),
    .dsn           ( 2'b11         ),
    .flash_visible ( flash_visible ),
    .ioctl_addr    ( 2'd0          ),
    .ioctl_din     (               ),
    .debug_bus     ( 8'd0          ),
    .st_dout       (               )
);
`else
localparam PF1_SIM="", PF2_SIM="", PF3_SIM="", PF4_SIM="", RS1_SIM="", RS2_SIM="", CTRL_SIM="";
wire flash_visible = sprite_frame;
wire latch_left = objl_latch, latch_right = objr_latch;
`endif

wire        tile1l_request, tile1l_ready;
wire [21:2] tile1l_logical;
wire [10:0] tile1l_key, tile1l_physical;
wire [31:0] tile1l_bus, tile1l_decrypted;
wire        tile1r_request, tile1r_ready;
wire [21:2] tile1r_logical;
wire [10:0] tile1r_key, tile1r_physical;
wire [31:0] tile1r_bus, tile1r_decrypted;
wire [15:0] bank1;

jtcninja_deco16ic #(
    .SIMFILE1 ( PF1_SIM    ),
    .SIMFILE2 ( PF2_SIM    ),
    .SIMFILRS ( RS1_SIM    ),
    .MMRSEEK  ( 0          ),
    .MMRFILE  ( CTRL_SIM   ),
    .COLS     ( 42         ),
    .HLAST    ( HLAST-9'd1 ),
    .PFAW     ( 11         ),
    .RSAW     ( 10         ),
    .BANKW    ( 3          ),
    .ENDIAN   ( 0          )
) u_tile1(
    .rst            ( rst                                         ),
    .clk            ( clk                                         ),
    .pxl_cen        ( pxl_cen                                     ),
    .render_en      ( render_en                                   ),
    .hs             ( HS                                          ),
    .vdump          ( v                                           ),
    .hdump          ( h                                           ),
    .flip           ( 1'b0                                        ),
    .fullheight     ( 1'b0                                        ),
    .scrollx_offset ( 16'd0                                       ),
    .cpu_addr       ( cpu_addr                                    ),
    .cpu_dout       ( cpu_data                                    ),
    .pf1_we         ( {2{tile_select[0] && cpu_write}} & mask     ),
    .pf2_we         ( {2{tile_select[1] && cpu_write}} & mask     ),
    .ctrl_addr      ( cpu_addr[4:2]                               ),
    .ctrl_cs        ( control_select[0]                           ),
    .cpu_rnw        ( !cpu_write                                  ),
    .cpu_dsn        ( dsn                                         ),
    .ctrl_dout      ( ctrl1                                       ),
    .flip_ctl       (                                             ),
    .pf2_enabled    (                                             ),
    .pf1_dout       ( pf1                                         ),
    .pf2_dout       ( pf2                                         ),
    .bank_ctl       ( bank1                                       ),
    .pf1_pswap      ( 1'b0                                        ),
    .pf2_pswap      ( 1'b0                                        ),
    .pf1_rowmajor   ( 1'b0                                        ),
    .pf2_rowmajor   ( 1'b0                                        ),
    .pf1_bank       ( {bank1[5],bank1[6],bank1[4]}                ),
    .pf2_bank       ( {bank1[13],bank1[14],bank1[12]}             ),
    .rs_split       ( 1'b1                                        ),
    .rs_addr        ( {row_select[1],cpu_addr[11:2]}              ),
    .rs_we          ( {2{(|row_select[1:0]) && cpu_write}} & mask ),
    .rs_dout        ( row1                                        ),
    .pf1_pxl        ( pf1_pixel                                   ),
    .pf1_romcs      ( tile1l_request                              ),
    .pf1_roma       ( tile1l_logical                              ),
    .pf1_romdata    ( tile1l_bus                                  ),
    .pf1_romok      ( tile1l_ready                                ),
    .pf2_pxl        ( pf2_pixel                                   ),
    .pf2_romcs      ( tile1r_request                              ),
    .pf2_roma       ( tile1r_logical                              ),
    .pf2_romdata    ( tile1r_bus                                  ),
    .pf2_romok      ( tile1r_ready                                ),
    .ioctl_addr     ( 4'd0                                        ),
    .ioctl_din      (                                             ),
    .debug_bus      ( 8'd0                                        ),
    .st_dout        (                                             )
);

jtdeco56 #(
    .WORDS ( 2 )
) u_deco56_1(
    .clk       ( clk              ),
    .logical1  ( tile1l_key       ),
    .logical2  ( tile1r_key       ),
    .din1      ( tile1l_data      ),
    .din2      ( tile1r_data      ),
    .physical1 ( tile1l_physical  ),
    .physical2 ( tile1r_physical  ),
    .dout1     ( tile1l_decrypted ),
    .dout2     ( tile1r_decrypted )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_tile1l_rom(
    .rst            ( rst                  ),
    .clk            ( clk                  ),
    .encrypted      ( 1'b1                 ),
    .cs             ( tile1l_request       ),
    .addr           ( tile1l_logical[21:2] ),
    .key_addr       ( tile1l_key           ),
    .physical_addr  ( tile1l_physical      ),
    .decrypted_data ( tile1l_decrypted     ),
    .data           ( tile1l_bus           ),
    .ok             ( tile1l_ready         ),
    .sdr_cs         ( tile1l_cs            ),
    .sdr_addr       ( tile1l_addr          ),
    .sdr_data       ( tile1l_data          ),
    .sdr_ok         ( tile1l_ok            )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_tile1r_rom(
    .rst            ( rst                  ),
    .clk            ( clk                  ),
    .encrypted      ( 1'b1                 ),
    .cs             ( tile1r_request       ),
    .addr           ( tile1r_logical[21:2] ),
    .key_addr       ( tile1r_key           ),
    .physical_addr  ( tile1r_physical      ),
    .decrypted_data ( tile1r_decrypted     ),
    .data           ( tile1r_bus           ),
    .ok             ( tile1r_ready         ),
    .sdr_cs         ( tile1r_cs            ),
    .sdr_addr       ( tile1r_addr          ),
    .sdr_data       ( tile1r_data          ),
    .sdr_ok         ( tile1r_ok            )
);

wire        tile2l_request, tile2l_ready;
wire [21:2] tile2l_logical;
wire [10:0] tile2l_key, tile2l_physical;
wire [31:0] tile2l_bus, tile2l_decrypted;
wire        tile2r_request, tile2r_ready;
wire [21:2] tile2r_logical;
wire [10:0] tile2r_key, tile2r_physical;
wire [31:0] tile2r_bus, tile2r_decrypted;
wire [15:0] bank2;

jtcninja_deco16ic #(
    .SIMFILE1 ( PF3_SIM    ),
    .SIMFILE2 ( PF4_SIM    ),
    .SIMFILRS ( RS2_SIM    ),
    .MMRSEEK  ( 16         ),
    .MMRFILE  ( CTRL_SIM   ),
    .COLS     ( 42         ),
    .HLAST    ( HLAST-9'd1 ),
    .PFAW     ( 11         ),
    .RSAW     ( 10         ),
    .BANKW    ( 3          ),
    .ENDIAN   ( 0          )
) u_tile2(
    .rst            ( rst                                         ),
    .clk            ( clk                                         ),
    .pxl_cen        ( pxl_cen                                     ),
    .render_en      ( render_en                                   ),
    .hs             ( HS                                          ),
    .vdump          ( v                                           ),
    .hdump          ( h                                           ),
    .flip           ( 1'b0                                        ),
    .fullheight     ( 1'b0                                        ),
    .scrollx_offset ( 16'd0                                       ),
    .cpu_addr       ( cpu_addr                                    ),
    .cpu_dout       ( cpu_data                                    ),
    .pf1_we         ( {2{tile_select[2] && cpu_write}} & mask     ),
    .pf2_we         ( {2{tile_select[3] && cpu_write}} & mask     ),
    .ctrl_addr      ( cpu_addr[4:2]                               ),
    .ctrl_cs        ( control_select[1]                           ),
    .cpu_rnw        ( !cpu_write                                  ),
    .cpu_dsn        ( dsn                                         ),
    .ctrl_dout      ( ctrl2                                       ),
    .flip_ctl       (                                             ),
    .pf2_enabled    (                                             ),
    .pf1_dout       ( pf3                                         ),
    .pf2_dout       ( pf4                                         ),
    .bank_ctl       ( bank2                                       ),
    .pf1_pswap      ( 1'b0                                        ),
    .pf2_pswap      ( 1'b0                                        ),
    .pf1_rowmajor   ( 1'b0                                        ),
    .pf2_rowmajor   ( 1'b0                                        ),
    .pf1_bank       ( {bank2[5],bank2[6],bank2[4]}                ),
    .pf2_bank       ( {bank2[13],bank2[14],bank2[12]}             ),
    .rs_split       ( 1'b1                                        ),
    .rs_addr        ( {row_select[3],cpu_addr[11:2]}              ),
    .rs_we          ( {2{(|row_select[3:2]) && cpu_write}} & mask ),
    .rs_dout        ( row2                                        ),
    .pf1_pxl        ( pf3_pixel                                   ),
    .pf1_romcs      ( tile2l_request                              ),
    .pf1_roma       ( tile2l_logical                              ),
    .pf1_romdata    ( tile2l_bus                                  ),
    .pf1_romok      ( tile2l_ready                                ),
    .pf2_pxl        ( pf4_pixel                                   ),
    .pf2_romcs      ( tile2r_request                              ),
    .pf2_roma       ( tile2r_logical                              ),
    .pf2_romdata    ( tile2r_bus                                  ),
    .pf2_romok      ( tile2r_ready                                ),
    .ioctl_addr     ( 4'd0                                        ),
    .ioctl_din      (                                             ),
    .debug_bus      ( 8'd0                                        ),
    .st_dout        (                                             )
);

jtdeco56 #(
    .WORDS ( 2 )
) u_deco56_2(
    .clk       ( clk              ),
    .logical1  ( tile2l_key       ),
    .logical2  ( tile2r_key       ),
    .din1      ( tile2l_data      ),
    .din2      ( tile2r_data      ),
    .physical1 ( tile2l_physical  ),
    .physical2 ( tile2r_physical  ),
    .dout1     ( tile2l_decrypted ),
    .dout2     ( tile2r_decrypted )
);

jtdeco56_rom #(
    .AW ( 18 )
) u_tile2l_rom(
    .rst            ( rst                  ),
    .clk            ( clk                  ),
    .encrypted      ( 1'b1                 ),
    .cs             ( tile2l_request       ),
    .addr           ( tile2l_logical[19:2] ),
    .key_addr       ( tile2l_key           ),
    .physical_addr  ( tile2l_physical      ),
    .decrypted_data ( tile2l_decrypted     ),
    .data           ( tile2l_bus           ),
    .ok             ( tile2l_ready         ),
    .sdr_cs         ( tile2l_cs            ),
    .sdr_addr       ( tile2l_addr          ),
    .sdr_data       ( tile2l_data          ),
    .sdr_ok         ( tile2l_ok            )
);

jtdeco56_rom #(
    .AW ( 18 )
) u_tile2r_rom(
    .rst            ( rst                  ),
    .clk            ( clk                  ),
    .encrypted      ( 1'b1                 ),
    .cs             ( tile2r_request       ),
    .addr           ( tile2r_logical[19:2] ),
    .key_addr       ( tile2r_key           ),
    .physical_addr  ( tile2r_physical      ),
    .decrypted_data ( tile2r_decrypted     ),
    .data           ( tile2r_bus           ),
    .ok             ( tile2r_ready         ),
    .sdr_cs         ( tile2r_cs            ),
    .sdr_addr       ( tile2r_addr          ),
    .sdr_data       ( tile2r_data          ),
    .sdr_ok         ( tile2r_ok            )
);

jtbackfi_objrom u_objrom(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .left_cs    ( objl_cs   ),
    .left_addr  ( objl_addr ),
    .left_data  ( objl_data ),
    .left_ok    ( objl_ok   ),
    .right_cs   ( objr_cs   ),
    .right_addr ( objr_addr ),
    .right_data ( objr_data ),
    .right_ok   ( objr_ok   ),
    .rom_cs     ( obj_cs    ),
    .rom_addr   ( obj_addr  ),
    .rom_data   ( obj_data  ),
    .rom_ok     ( obj_ok    )
);

jtbackfi_objsnap u_snap_left(
    .clk         ( clk             ),
    .rst         ( rst             ),
    .latch       ( latch_left      ),
    .publish     ( sprite_publish  ),
    .live_addr   ( ramobjl_rd      ),
    .live_data   ( ramobjl_q       ),
    .render_slot ( left_scan[10:2] ),
    .render_data ( left_entry      ),
    .valid       ( left_valid      )
);

jtbackfi_objsnap u_snap_right(
    .clk         ( clk              ),
    .rst         ( rst              ),
    .latch       ( latch_right      ),
    .publish     ( sprite_publish   ),
    .live_addr   ( ramobjr_rd       ),
    .live_data   ( ramobjr_q        ),
    .render_slot ( right_scan[10:2] ),
    .render_data ( right_entry      ),
    .valid       ( right_valid      )
);

jtcninja_decospr #(
    .CODEW         ( 15     ),
    .SPRW          ( 9      ),
    .LASTSPR       ( 511    ),
    .FIXED_FLASH   ( 1      ),
    .LINE_DEADLINE ( 1      ),
    .PACKED_ORAM   ( 1      ),
    .XVIS_END      ( 9'd321 )
) u_sprites_left(
    .rst           ( rst || !render_en[0] || !left_valid ),
    .clk           ( clk                                 ),
    .pxl_cen       ( pxl_cen                             ),
    .flip          ( 1'b1                                ),
    .pswap         ( 1'b0                                ),
    .HS            ( LHBL                                ),
    .LHBL          ( LHBL                                ),
    .LVBL          ( LVBL                                ),
    .vrender       ( sprite_v                            ),
    .hdump         ( sprite_h                            ),
    .flash_visible ( flash_visible                       ),
    .oram_addr     ( left_scan                           ),
    .oram_dout     ( left_entry                          ),
    .rom_cs        ( objl_cs                             ),
    .rom_addr      ( objl_addr                           ),
    .rom_data      ( objl_data                           ),
    .rom_ok        ( objl_ok                             ),
    .pxl           ( left_sprite                         )
);

jtcninja_decospr #(
    .CODEW         ( 15     ),
    .SPRW          ( 9      ),
    .LASTSPR       ( 511    ),
    .FIXED_FLASH   ( 1      ),
    .LINE_DEADLINE ( 1      ),
    .PACKED_ORAM   ( 1      ),
    .XVIS_END      ( 9'd321 )
) u_sprites_right(
    .rst           ( rst || !render_en[1] || !right_valid ),
    .clk           ( clk                                  ),
    .pxl_cen       ( pxl_cen                              ),
    .flip          ( 1'b1                                 ),
    .pswap         ( 1'b0                                 ),
    .HS            ( LHBL                                 ),
    .LHBL          ( LHBL                                 ),
    .LVBL          ( LVBL                                 ),
    .vrender       ( sprite_v                             ),
    .hdump         ( sprite_h                             ),
    .flash_visible ( flash_visible                        ),
    .oram_addr     ( right_scan                           ),
    .oram_dout     ( right_entry                          ),
    .rom_cs        ( objr_cs                              ),
    .rom_addr      ( objr_addr                            ),
    .rom_data      ( objr_data                            ),
    .rom_ok        ( objr_ok                              ),
    .pxl           ( right_sprite                         )
);

jtbackfi_colmix u_mix(
    .clk           ( clk                                       ),
    .pxl_cen       ( pxl_cen                                   ),
    .LHBL          ( LHBL                                      ),
    .LVBL          ( LVBL                                      ),
    .right         ( right_active                              ),
    .priority_mode ( right_active ? prio_r : prio_l            ),
    .tile1         ( right_active ? pf2_pixel : pf1_pixel      ),
    .tile2         ( right_active ? pf4_pixel : pf3_pixel      ),
    .sprite        ( right_active ? right_sprite : left_sprite ),
    .pal_addr      ( pal_rd                                    ),
    .pal_data      ( pal_data                                  ),
    .red           ( red                                       ),
    .green         ( green                                     ),
    .blue          ( blue                                      )
);

endmodule
