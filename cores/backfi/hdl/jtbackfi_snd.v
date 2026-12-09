/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtbackfi_snd(
    input                     rst, clk, cen,
    input                     cs, rd, wr, addr,
    input        [ 7:0]       din,
    output       [ 7:0]       dout,
    output                    ready,
    output                    rom_cs,
    output       [21:0]       rom_addr,
    input        [ 7:0]       rom_data,
    input                     rom_ok,
    output signed [15:0]      left, right,
    output                    sample
);

`ifdef NOSOUND
assign dout     = 8'hff;
assign ready    = 1'b1;
assign rom_cs   = 0;
assign rom_addr = 0;
assign left     = 0;
assign right    = 0;
assign sample   = 0;
`else
wire [23:0] chip_addr;
wire        chip_cs;
wire        out_of_range = |chip_addr[23:22];
assign rom_cs   = chip_cs && !out_of_range;
assign rom_addr = chip_addr[21] ? chip_addr[21:0] : {1'b0,chip_addr[19:0],chip_addr[20]};

jtymz280b u_ymz(
    .rst       ( rst                             ),
    .clk       ( clk                             ),
    .cen       ( cen                             ),
    .cs        ( cs                              ),
    .wr        ( wr                              ),
    .rd        ( rd                              ),
    .addr      ( addr                            ),
    .din       ( din                             ),
    .dout      ( dout                            ),
    .cpu_ready ( ready                           ),
    .irq       (                                 ),
    .rom_addr  ( chip_addr                       ),
    .rom_cs    ( chip_cs                         ),
    .rom_we    (                                 ),
    .rom_dout  (                                 ),
    .rom_data  ( out_of_range ? 8'hff : rom_data ),
    .rom_ok    ( out_of_range || rom_ok          ),
    .snd_l     ( left                            ),
    .snd_r     ( right                           ),
    .sample    ( sample                          ),
    .overrun   (                                 )
);
`endif

endmodule
