/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

// PC080SN dual tilemap generator
// Master XTAL 26.686 MHz: PC080SN clock 13.343 MHz (/2), dot clock 6.6715 MHz (/4)
// PCB timing (sch/risle/misc.kicad_sch): 424x262 total (15.735 kHz HSync, 60.056 Hz VSync)

module jtrastan_scr(
    input           rst,
    input           clk,
    input           pxl_cen,
    input           pxl2_cen,

    output          HS,
    output          VS,
    output          LHBL,
    output          LVBL,
    output          flip,
    output   [ 8:0] hdump,
    output   [ 8:0] vrender,

    input    [18:1] main_addr,
    input    [15:0] main_dout,
    input    [ 1:0] main_dsn,
    input           main_rnw,
    input           scr_cs,        // selection from address decoder
    output          dtackn,

    input    [ 4:0] ioctl_addr,
    output   [ 7:0] ioctl_din,

`ifdef RASTAN_SCRRAM_SDRAM
    output   [15:2] ram0_addr,
    input    [31:0] ram0_data,
    input           ram0_ok,
    output          ram0_cs,
    output   [15:2] ram1_addr,
    input    [31:0] ram1_data,
    input           ram1_ok,
    output          ram1_cs,
`else
    output   [15:2] ram_addr,
    input    [31:0] ram_data,
`endif

    output   [19:2] rom0_addr,
    input    [31:0] rom0_data,
    input           rom0_ok,
    output          rom0_cs,

    output   [19:2] rom1_addr,
    input    [31:0] rom1_data,
    input           rom1_ok,
    output          rom1_cs,

    output   [10:0] scr1_pxl,
    output   [10:0] scr0_pxl,

    input    [ 7:0] debug_bus,
    output   [ 7:0] debug_view
);

wire [ 8:0] vdump;
wire [15:0] scr0_hpos, scr1_hpos, scr0_vpos, scr1_vpos;
`ifndef RASTAN_SCRRAM_SDRAM
wire [15:2] ram0_addr, ram1_addr;
wire [31:0] ram0_data, ram1_data;
wire        ram0_cs, ram1_cs, ram0_ok, ram1_ok;
`endif

assign dtackn = 0;
assign debug_view = scr1_hpos[8:1];

jtrastan_mmr u_mmr(
    .rst        ( rst                                ),
    .clk        ( clk                                ),
    .cs         ( scr_cs                             ),
    .addr       ({main_addr[18:16],main_addr[1]}     ),
    .rnw        ( main_rnw                           ),
    .din        ( main_dout                          ),
    .dsn        ( main_dsn                           ),
    .scr0_vpos  ( scr0_vpos                          ),
    .scr1_vpos  ( scr1_vpos                          ),
    .scr0_hpos  ( scr0_hpos                          ),
    .scr1_hpos  ( scr1_hpos                          ),
    .flip       ( flip                               ),
    .ioctl_addr ( ioctl_addr                         ),
    .ioctl_din  ( ioctl_din                          ),
    .debug_bus  ( debug_bus                          ),
    .st_dout    (                                    )
);

// PCB timing (sch/risle/misc.kicad_sch):
// Horizontal: 320 active + 44 front porch + 16 HSync + 44 back porch = 424 px
// Vertical:   240 active +  4 front porch +  4 VSync + 14 back porch = 262 lines
jtframe_vtimer #(
    .VB_START   ( 9'd239 ),
    .VS_START   ( 9'd243 ),
    .VS_END     ( 9'd247 ),
    .VB_END     ( 9'd261 ),
    .HB_END     ( 9'd10  ),
    .HB_START   ( 9'd330 ),
    .HS_START   ( 9'd374 ),
    .HS_END     ( 9'd390 ),
    .H_VSYNC    ( 9'd374 ),
    .HCNT_END   ( 9'd423 )
) u_vtimer(
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .vdump      (           ),
    .vrender    ( vdump     ),
    .vrender1   ( vrender   ),
    .H          ( hdump     ),
    .Hinit      (           ),
    .Vinit      (           ),
    .LHBL       ( LHBL      ),
    .LVBL       ( LVBL      ),
    .HS         ( HS        ),
    .VS         ( VS        )
);

jtrastan_tilemap u_scr0( // background
    .rst        ( rst       ),
    .clk        ( clk       ),

    .flip       ( flip      ),
    .hdump      ( hdump     ),
    .vdump      ( vdump     ),

    .hpos       ( scr0_hpos[8:0] ),
    .vpos       ( scr0_vpos[8:0] ),

    .ram_addr   ( ram0_addr ),
    .ram_data   ( ram0_data ),
    .ram_ok     ( ram0_ok   ),
    .ram_cs     ( ram0_cs   ),

    .rom_addr   ( rom0_addr ),
    .rom_data   ( rom0_data ),
    .rom_ok     ( rom0_ok   ),
    .rom_cs     ( rom0_cs   ),

    .pxl        ( scr0_pxl  ),
    .debug_bus  ( debug_bus )
);

jtrastan_tilemap #(1) u_scr1( // foreground
    .rst        ( rst       ),
    .clk        ( clk       ),

    .flip       ( flip      ),
    .hdump      ( hdump     ),
    .vdump      ( vdump     ),

    .hpos       ( scr1_hpos[8:0] ),
    .vpos       ( scr1_vpos[8:0] ),

    .ram_addr   ( ram1_addr ),
    .ram_data   ( ram1_data ),
    .ram_ok     ( ram1_ok   ),
    .ram_cs     ( ram1_cs   ),

    .rom_addr   ( rom1_addr ),
    .rom_data   ( rom1_data ),
    .rom_ok     ( rom1_ok   ),
    .rom_cs     ( rom1_cs   ),

    .pxl        ( scr1_pxl  ),
    .debug_bus  ( debug_bus )
);

`ifndef RASTAN_SCRRAM_SDRAM
jtframe_ram_rdmux #(.AW(14),.DW(32)) u_vram_mux(
    .clk    ( clk       ),
    .addr   ( ram_addr  ),
    .data   ( ram_data  ),
    .addr_a ( ram0_addr ),
    .addr_b ( ram1_addr ),
    .cs_a   ( ram0_cs   ),
    .cs_b   ( ram1_cs   ),
    .douta  ( ram0_data ),
    .doutb  ( ram1_data ),
    .ok_a   ( ram0_ok   ),
    .ok_b   ( ram1_ok   )
);
`endif

endmodule
