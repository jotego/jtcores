/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_video(
    input             rst, clk, pxl_cen,
    input      [12:1] cpu_addr,
    input      [15:0] cpu_dout,
    input      [ 1:0] cpu_we, ctl_cs, rs_cs,
    input      [ 3:0] pf_cs,
    output     [15:0] pf1_cpu, pf2_cpu, pf3_cpu, pf4_cpu, rs_cpu,
    output     [ 9:0] obj1_ram_addr, obj2_ram_addr,
    input      [47:0] obj1_ram_data, obj2_ram_data,
    output            gfx1_cs, gfx2_cs, gfx3_cs, gfx4_cs, obj1_cs, obj2_cs,
    output     [21:2] gfx1_addr, gfx2_addr, gfx3_addr, gfx4_addr, obj1_addr,
    output     [19:2] obj2_addr,
    input      [31:0] gfx1_data, gfx2_data, gfx3_data, gfx4_data, obj1_data, obj2_data,
    input             gfx1_ok, gfx2_ok, gfx3_ok, gfx4_ok, obj1_ok, obj2_ok,
    output     [ 7:0] pf1, pf2, pf3, pf4,
    output     [11:0] sprite1, sprite2,
    output            pf4_enabled, flip, LHBL, LVBL, HS, VS
);

`ifdef SIMSCENE
localparam FIXED_FLASH = 1;
reg [7:0] flash [0:0];
initial $readmemh("wizdfi_flash.hex",flash);
wire flash_visible = flash[0][0];
`else
localparam FIXED_FLASH = 0;
wire flash_visible = 1'b0;
`endif

localparam [8:0] HLAST = 9'd441;

wire [ 8:0] hdump, vdump, vrender;
wire [15:0] bank0, bank1;
wire [ 3:0] tile_cs, tile_ok;
wire [20:2] tile_addr [0:3];
wire [21:2] region_addr [0:3];
wire [31:0] tile_data [0:3], decrypted [0:3];
wire [10:0] logical_addr [0:3], physical_addr [0:3];
reg  [ 3:0] char_mode;

always @(posedge clk) begin
    if (rst) char_mode <= 0;
    else if (cpu_addr[3:1] == 3'd6) begin
        if (ctl_cs[0] && cpu_we[0]) char_mode[0] <= cpu_dout[7];
        if (ctl_cs[0] && cpu_we[1]) char_mode[1] <= cpu_dout[15];
        if (ctl_cs[1] && cpu_we[0]) char_mode[2] <= cpu_dout[7];
        if (ctl_cs[1] && cpu_we[1]) char_mode[3] <= cpu_dout[15];
    end
end

assign region_addr[0] = char_mode[0] ? {5'b11000, tile_addr[0][16:2]} : {1'b0,tile_addr[0]};
assign region_addr[1] = char_mode[1] ? {5'b11000, tile_addr[1][16:2]} : {1'b0,tile_addr[1]};
assign region_addr[2] = char_mode[2] ? {5'b11000, tile_addr[2][16:2]} : {2'b10,tile_addr[2][19:2]};
assign region_addr[3] = char_mode[3] ? {5'b11000, tile_addr[3][16:2]} : {2'b10,tile_addr[3][19:2]};

jtframe_vtimer #(
    .HB_START ( 9'd319 ),
    .HB_END   ( HLAST  ),
    .HS_START ( 9'd364 ),
    .HINIT    ( 9'd319 ),
    .VB_START ( 9'd247 ),
    .VB_END   ( 9'd7   ),
    .VCNT_END ( 9'd272 ),
    .VS_START ( 9'd263 )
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

jtcninja_deco16ic #(
    .BANKW        ( 2       ),
    .PFAW         ( 11      ),
    .COLS         ( 42      ),
    .HLAST        ( HLAST   ),
    .SCREEN_WIDTH ( 10'd320 )
) u_tilegen0(
    .rst            ( rst                                                                   ),
    .clk            ( clk                                                                   ),
    .pxl_cen        ( pxl_cen                                                               ),
    .render_en      ( 2'b11                                                                  ),
    .hs             ( HS                                                                    ),
    .hdump          ( hdump                                                                 ),
    .vdump          ( vdump                                                                 ),
    .flip           ( flip                                                                  ),
    .fullheight     ( 1'b0                                                                  ),
    .scrollx_offset ( 16'd0                                                                 ),
    .cpu_addr       ( cpu_addr[11:1]                                                        ),
    .cpu_dout       ( (ctl_cs[0] && cpu_addr[3:1] == 3'd6) ? cpu_dout & 16'h9f9f : cpu_dout ),
    .pf1_we         ( {2{pf_cs[0]}} & cpu_we                                                ),
    .pf2_we         ( {2{pf_cs[1]}} & cpu_we                                                ),
    .ctrl_addr      ( cpu_addr[3:1]                                                         ),
    .ctrl_cs        ( ctl_cs[0]                                                             ),
    .cpu_rnw        ( !(|cpu_we)                                                            ),
    .cpu_dsn        ( ~cpu_we                                                               ),
    .ctrl_dout      (                                                                       ),
    .flip_ctl       ( flip                                                                  ),
    .pf2_enabled    (                                                                       ),
    .pf1_dout       ( pf1_cpu                                                               ),
    .pf2_dout       ( pf2_cpu                                                               ),
    .bank_ctl       ( bank0                                                                 ),
    .pf1_pswap      ( 1'b0                                                                  ),
    .pf2_pswap      ( 1'b0                                                                  ),
    .pf1_rowmajor   ( 1'b0                                                                  ),
    .pf2_rowmajor   ( 1'b0                                                                  ),
    .pf1_bank       ( {1'b0,bank0[5:4]}                                                     ),
    .pf2_bank       ( {1'b0,bank0[13:12]}                                                   ),
    .rs_split       ( 1'b1                                                                  ),
    .rs_addr        ( 11'd0                                                                 ),
    .rs_we          ( 2'b00                                                                 ),
    .rs_dout        (                                                                       ),
    .pf1_pxl        ( pf1                                                                   ),
    .pf2_pxl        ( pf2                                                                   ),
    .pf1_romcs      ( tile_cs[0]                                                            ),
    .pf1_roma       ( tile_addr[0]                                                          ),
    .pf1_romdata    ( tile_data[0]                                                          ),
    .pf1_romok      ( tile_ok[0]                                                            ),
    .pf2_romcs      ( tile_cs[1]                                                            ),
    .pf2_roma       ( tile_addr[1]                                                          ),
    .pf2_romdata    ( tile_data[1]                                                          ),
    .pf2_romok      ( tile_ok[1]                                                            ),
    .ioctl_addr     ( 4'd0                                                                  ),
    .ioctl_din      (                                                                       ),
    .debug_bus      ( 8'd0                                                                  ),
    .st_dout        (                                                                       )
);

jtcninja_deco16ic #(
    .BANKW        ( 2       ),
    .PFAW         ( 11      ),
    .COLS         ( 42      ),
    .HLAST        ( HLAST   ),
    .SCREEN_WIDTH ( 10'd320 )
) u_tilegen1(
    .rst            ( rst                       ),
    .clk            ( clk                       ),
    .pxl_cen        ( pxl_cen                   ),
    .render_en      ( 2'b11                      ),
    .hs             ( HS                        ),
    .hdump          ( hdump                     ),
    .vdump          ( vdump                     ),
    .flip           ( flip                      ),
    .fullheight     ( 1'b0                      ),
    .scrollx_offset ( 16'd0                     ),
    .cpu_addr       ( cpu_addr[11:1]            ),
    .cpu_dout       ( cpu_dout                  ),
    .pf1_we         ( {2{pf_cs[2]}} & cpu_we    ),
    .pf2_we         ( {2{pf_cs[3]}} & cpu_we    ),
    .ctrl_addr      ( cpu_addr[3:1]             ),
    .ctrl_cs        ( ctl_cs[1]                 ),
    .cpu_rnw        ( !(|cpu_we)                ),
    .cpu_dsn        ( ~cpu_we                   ),
    .ctrl_dout      (                           ),
    .flip_ctl       (                           ),
    .pf2_enabled    ( pf4_enabled               ),
    .pf1_dout       ( pf3_cpu                   ),
    .pf2_dout       ( pf4_cpu                   ),
    .bank_ctl       ( bank1                     ),
    .pf1_pswap      ( 1'b0                      ),
    .pf2_pswap      ( 1'b0                      ),
    .pf1_rowmajor   ( 1'b0                      ),
    .pf2_rowmajor   ( 1'b0                      ),
    .pf1_bank       ( {1'b0,bank1[5:4]}         ),
    .pf2_bank       ( {1'b0,bank1[13:12]}       ),
    .rs_split       ( 1'b1                      ),
    .rs_addr        ( {rs_cs[1],cpu_addr[10:1]} ),
    .rs_we          ( {2{|rs_cs}} & cpu_we      ),
    .rs_dout        ( rs_cpu                    ),
    .pf1_pxl        ( pf3                       ),
    .pf2_pxl        ( pf4                       ),
    .pf1_romcs      ( tile_cs[2]                ),
    .pf1_roma       ( tile_addr[2]              ),
    .pf1_romdata    ( tile_data[2]              ),
    .pf1_romok      ( tile_ok[2]                ),
    .pf2_romcs      ( tile_cs[3]                ),
    .pf2_roma       ( tile_addr[3]              ),
    .pf2_romdata    ( tile_data[3]              ),
    .pf2_romok      ( tile_ok[3]                ),
    .ioctl_addr     ( 4'd0                      ),
    .ioctl_din      (                           ),
    .debug_bus      ( 8'd0                      ),
    .st_dout        (                           )
);

jtdeco56 #(
    .WORDS         ( 2                    ),
    .ADDRESS_TABLE ( "deco74_address.hex" ),
    .XOR_TABLE     ( "deco74_xor.hex"     ),
    .SWAP_TABLE    ( "deco74_swap.hex"    )
) u_deco74_0(
    .clk       ( clk              ),
    .logical1  ( logical_addr[0]  ),
    .logical2  ( logical_addr[1]  ),
    .din1      ( gfx1_data        ),
    .din2      ( gfx2_data        ),
    .physical1 ( physical_addr[0] ),
    .physical2 ( physical_addr[1] ),
    .dout1     ( decrypted[0]     ),
    .dout2     ( decrypted[1]     )
);

jtdeco56 #(
    .WORDS         ( 2                    ),
    .ADDRESS_TABLE ( "deco74_address.hex" ),
    .XOR_TABLE     ( "deco74_xor.hex"     ),
    .SWAP_TABLE    ( "deco74_swap.hex"    )
) u_deco74_1(
    .clk       ( clk              ),
    .logical1  ( logical_addr[2]  ),
    .logical2  ( logical_addr[3]  ),
    .din1      ( gfx3_data        ),
    .din2      ( gfx4_data        ),
    .physical1 ( physical_addr[2] ),
    .physical2 ( physical_addr[3] ),
    .dout1     ( decrypted[2]     ),
    .dout2     ( decrypted[3]     )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_fetch1(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile_cs[0]       ),
    .addr           ( region_addr[0]   ),
    .key_addr       ( logical_addr[0]  ),
    .physical_addr  ( physical_addr[0] ),
    .decrypted_data ( decrypted[0]     ),
    .data           ( tile_data[0]     ),
    .ok             ( tile_ok[0]       ),
    .sdr_cs         ( gfx1_cs          ),
    .sdr_addr       ( gfx1_addr        ),
    .sdr_data       ( gfx1_data        ),
    .sdr_ok         ( gfx1_ok          )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_fetch2(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile_cs[1]       ),
    .addr           ( region_addr[1]   ),
    .key_addr       ( logical_addr[1]  ),
    .physical_addr  ( physical_addr[1] ),
    .decrypted_data ( decrypted[1]     ),
    .data           ( tile_data[1]     ),
    .ok             ( tile_ok[1]       ),
    .sdr_cs         ( gfx2_cs          ),
    .sdr_addr       ( gfx2_addr        ),
    .sdr_data       ( gfx2_data        ),
    .sdr_ok         ( gfx2_ok          )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_fetch3(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile_cs[2]       ),
    .addr           ( region_addr[2]   ),
    .key_addr       ( logical_addr[2]  ),
    .physical_addr  ( physical_addr[2] ),
    .decrypted_data ( decrypted[2]     ),
    .data           ( tile_data[2]     ),
    .ok             ( tile_ok[2]       ),
    .sdr_cs         ( gfx3_cs          ),
    .sdr_addr       ( gfx3_addr        ),
    .sdr_data       ( gfx3_data        ),
    .sdr_ok         ( gfx3_ok          )
);

jtdeco56_rom #(
    .AW ( 20 )
) u_fetch4(
    .rst            ( rst              ),
    .clk            ( clk              ),
    .encrypted      ( 1'b1             ),
    .cs             ( tile_cs[3]       ),
    .addr           ( region_addr[3]   ),
    .key_addr       ( logical_addr[3]  ),
    .physical_addr  ( physical_addr[3] ),
    .decrypted_data ( decrypted[3]     ),
    .data           ( tile_data[3]     ),
    .ok             ( tile_ok[3]       ),
    .sdr_cs         ( gfx4_cs          ),
    .sdr_addr       ( gfx4_addr        ),
    .sdr_data       ( gfx4_data        ),
    .sdr_ok         ( gfx4_ok          )
);

jtcninja_decospr #(
    .PACKED_ORAM ( 1           ),
    .FIXED_FLASH ( FIXED_FLASH ),
    .CODEW       ( 15          ),
    .XBASE       ( 9'd304      ),
    .XFLIP_BASE  ( 9'd319      ),
    .XVIS_END    ( 9'd319      )
) u_sprite1(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .pxl_cen       ( pxl_cen       ),
    .flip          ( ~flip         ),
    .pswap         ( 1'b0          ),
    .HS            ( HS            ),
    .LHBL          ( LHBL          ),
    .LVBL          ( LVBL          ),
    .vrender       ( vrender       ),
    .flash_visible ( flash_visible ),
    .hdump         ( hdump         ),
    .oram_addr     ( obj1_ram_addr ),
    .oram_dout     ( obj1_ram_data ),
    .rom_cs        ( obj1_cs       ),
    .rom_addr      ( obj1_addr     ),
    .rom_data      ( obj1_data     ),
    .rom_ok        ( obj1_ok       ),
    .pxl           ( sprite1       )
);

jtcninja_decospr #(
    .PACKED_ORAM ( 1           ),
    .FIXED_FLASH ( FIXED_FLASH ),
    .CODEW       ( 13          ),
    .XBASE       ( 9'd304      ),
    .XFLIP_BASE  ( 9'd319      ),
    .XVIS_END    ( 9'd319      )
) u_sprite2(
    .rst           ( rst           ),
    .clk           ( clk           ),
    .pxl_cen       ( pxl_cen       ),
    .flip          ( ~flip         ),
    .pswap         ( 1'b0          ),
    .HS            ( HS            ),
    .LHBL          ( LHBL          ),
    .LVBL          ( LVBL          ),
    .vrender       ( vrender       ),
    .flash_visible ( flash_visible ),
    .hdump         ( hdump         ),
    .oram_addr     ( obj2_ram_addr ),
    .oram_dout     ( obj2_ram_data ),
    .rom_cs        ( obj2_cs       ),
    .rom_addr      ( obj2_addr     ),
    .rom_data      ( obj2_data     ),
    .rom_ok        ( obj2_ok       ),
    .pxl           ( sprite2       )
);

endmodule
