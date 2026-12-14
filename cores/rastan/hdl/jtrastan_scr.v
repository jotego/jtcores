/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 2-4-2022 */

// This module implements the pc080sn logic
// The original clock was 26.686MHz/2 = 13.343MHz
// Using 48MHz as basis, the ratio is 1073/3860
// Measurements on Operation Wolf reported in MAME
//    VSync - 60.0551Hz
//    HSync - 15.6742kHz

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

    output   [15:2] ram_addr,
    input    [31:0] ram_data,
    input           ram_ok,
    output          ram_cs,

    output   [19:2] rom0_addr,
    input    [31:0] rom0_data,
    input           rom0_ok,
    output          rom0_cs,

    output   [10:0] scr1_pxl,
    output   [10:0] scr0_pxl,

    input    [ 7:0] debug_bus,
    output   [ 7:0] debug_view
);

// The palette pipeline samples the visible strip at H=13..332.
wire        hinit = pxl_cen && hdump==9'd332;
wire        pxl_start = pxl_cen && hdump==9'd4;
wire [ 8:0] xoff = flip ? 9'd12 : 9'd16;
wire [ 8:0] tile_y = vrender + 9'd7;
wire [15:0] scr0_hpos, scr1_hpos, scr0_vpos, scr1_vpos;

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

// According to accurate PCB measurements
jtframe_vtimer #(
    .VB_START   ( 9'd239          ),
    .VB_END     ( 9'd239+9'd23    ),
    .VS_START   ( 9'd239+9'd7     ),
    .HB_END     ( 9'hA            ),
    .HB_START   ( 9'h14A          ),
    .HCNT_END   ( 9'd319+9'd104   ),
    .HS_START   ( 9'd320+9'd44    )
) u_vtimer(
    .clk        ( clk       ),
    .pxl_cen    ( pxl_cen   ),
    .vdump      (           ),
    .vrender    (           ),
    .vrender1   ( vrender   ),
    .H          ( hdump     ),
    .Hinit      (           ),
    .Vinit      (           ),
    .LHBL       ( LHBL      ),
    .LVBL       ( LVBL      ),
    .HS         ( HS        ),
    .VS         ( VS        )
);

pc080sn u_pc080sn(
    .rst          ( rst                        ),
    .clk          ( clk                        ),
    .pxl_cen      ( pxl_cen                    ),
    .hinit        ( hinit                      ),
    .pxl_start    ( pxl_start                  ),
    .line_active  ( vrender>=1 && vrender<=240 ),
    .flip         ( flip                       ),
    .vdump        ( tile_y                     ),
    .bg_hoff      ( scr0_hpos[8:0] - xoff      ),
    .bg_voff      ( scr0_vpos[8:0]             ),
    .fg_hoff      ( scr1_hpos[8:0] - xoff      ),
    .fg_voff      ( scr1_vpos[8:0]             ),
    .ram_addr     ( ram_addr                   ),
    .ram_data     ( ram_data                   ),
    .ram_ok       ( ram_ok                     ),
    .ram_cs       ( ram_cs                     ),
    .rom_addr     ( rom0_addr                  ),
    .rom_data     ( rom0_data                  ),
    .rom_ok       ( rom0_ok                    ),
    .rom_cs       ( rom0_cs                    ),
    .bg_pxl       ( scr0_pxl                   ),
    .fg_pxl       ( scr1_pxl                   )
);

endmodule
