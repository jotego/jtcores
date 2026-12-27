/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 23-12-2026 */

module jtargus_sound(
    input                rst, clk, cen, ym_cen,
    input         [ 7:0] command,
    output        [13:0] rom_addr,
    output               rom_cs,
    input         [ 7:0] rom_data,
    output signed [15:0] fm,
    output        [ 7:0] psg_a, psg_b, psg_c,
    output               sample,
    output        [ 7:0] st_dout
);

`ifndef NOSOUND
wire [15:0] addr;
wire [ 7:0] din, dout, ram_q, status;
wire        mreq_n, iorq_n, rd_n, wr_n, m1_n, irq_n;
wire        ram_cs, latch_cs, ym_cs, ram_cpu_cs, rst_n, ym_cs_n;

assign rom_addr   = addr[13:0];
assign rst_n      = ~rst;
assign ram_cpu_cs = ram_cs && rst_n;
assign ym_cs_n    = ~ym_cs;

jtargus_sndbus u_bus(
    .addr       ( addr     ),
    .mreq_n     ( mreq_n   ),
    .iorq_n     ( iorq_n   ),
    .rd_n       ( rd_n     ),
    .rom_data   ( rom_data ),
    .ram_data   ( ram_q    ),
    .command    ( command  ),
    .status     ( status   ),
    .rom_cs     ( rom_cs   ),
    .ram_cs     ( ram_cs   ),
    .latch_cs   ( latch_cs ),
    .ym_cs      ( ym_cs    ),
    .din        ( din      )
);

jt03 u_ym(
    .rst        ( rst                   ),
    .clk        ( clk                   ),
    .cen        ( ym_cen                ),
    .din        ( dout                  ),
    .addr       ( addr[0]               ),
    .cs_n       ( ym_cs_n               ),
    .wr_n       ( wr_n                  ),
    .dout       ( status                ),
    .irq_n      ( irq_n                 ),
    .IOA_in     ( 8'hff                 ),
    .IOB_in     ( 8'hff                 ),
    .IOA_out    (                       ),
    .IOB_out    (                       ),
    .IOA_oe     (                       ),
    .IOB_oe     (                       ),
    .psg_A      ( psg_a                 ),
    .psg_B      ( psg_b                 ),
    .psg_C      ( psg_c                 ),
    .psg_snd    (                       ),
    .fm_snd     ( fm                    ),
    .snd        (                       ),
    .snd_sample ( sample                ),
    .debug_view ( st_dout               )
);

jtframe_sysz80 #(.RAM_AW(11),.RECOVERY(0)) u_cpu(
    .rst_n      ( rst_n                 ),
    .clk        ( clk                   ),
    .cen        ( cen                   ),
    .cpu_cen    (                       ),
    .int_n      ( irq_n                 ),
    .nmi_n      ( 1'b1                  ),
    .busrq_n    ( 1'b1                  ),
    .busak_n    (                       ),
    .m1_n       ( m1_n                  ),
    .mreq_n     ( mreq_n                ),
    .iorq_n     ( iorq_n                ),
    .rd_n       ( rd_n                  ),
    .wr_n       ( wr_n                  ),
    .rfsh_n     (                       ),
    .halt_n     (                       ),
    .A          ( addr                  ),
    .cpu_din    ( din                   ),
    .cpu_dout   ( dout                  ),
    .ram_dout   ( ram_q                 ),
    .ram_cs     ( ram_cpu_cs            ),
    .rom_cs     ( 1'b0                  ),
    .rom_ok     ( 1'b1                  )
);
`else
assign rom_addr   = 0;
assign rom_cs     = 0;
assign fm         = 0;
assign psg_a      = 0;
assign psg_b      = 0;
assign psg_c      = 0;
assign sample     = 0;
assign st_dout    = 0;
`endif

endmodule
