/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_main(
    input             rst, clk, cen,
    input             dip_pause, irq_a, vec4, wait_n, busrq_n,
    output            busak_n,
    input      [12:0] dma_addr,
    output     [12:0] ram_addr,
    output            ram_we,
    input      [ 7:0] ram_dout,
    input      [ 7:0] sys, joy1, joy2, dsw1, dsw2,
    output     [16:0] main_addr,
    output            main_cs,
    input      [ 7:0] main_data, video_data,
    output     [15:0] addr,
    output     [ 7:0] dout,
    output            rd_n, wr_n, mreq_n, video_cs, snd_cs, flip_cs
);

`ifndef NOMAIN
wire gated_int_n, irq_rst;
wire rfsh_n, m1_n, iorq_n, int_n, ack;
wire ram_cs, bank_cs, port_cs;
wire [7:0] vector;
wire [2:0] bank;
reg  [7:0] din, port_data;

assign ram_addr    = busak_n ? addr[12:0] : dma_addr;
assign ram_we      = ram_cs && !wr_n;
assign irq_rst     = rst || !dip_pause;
assign gated_int_n = int_n || !dip_pause;

always @* begin
    case (addr[2:0])
        0: port_data = sys;
        1: port_data = joy1;
        2: port_data = joy2;
        3: port_data = dsw1;
        4: port_data = dsw2;
        default: port_data = 8'hff;
    endcase
    din = ack      ? vector     :
          rd_n     ? 8'hff      :
          main_cs  ? main_data  :
          ram_cs   ? ram_dout   :
          video_cs ? video_data :
          port_cs  ? port_data  : 8'hff;
end

jtargus_irq u_irq(
    .rst    ( irq_rst ),
    .clk    ( clk     ),
    .irq_a  ( irq_a   ),
    .vec4   ( vec4    ),
    .m1_n   ( m1_n    ),
    .iorq_n ( iorq_n  ),
    .int_n  ( int_n   ),
    .ack    ( ack     ),
    .vector ( vector  )
);

jtargus_bus u_bus(
    .rst      ( rst      ),
    .clk      ( clk      ),
    .busak_n  ( busak_n  ),
    .mreq_n   ( mreq_n   ),
    .rfsh_n   ( rfsh_n   ),
    .rd_n     ( rd_n     ),
    .wr_n     ( wr_n     ),
    .addr     ( addr     ),
    .dout     ( dout     ),
    .rom_addr ( main_addr ),
    .rom_cs   ( main_cs   ),
    .ram_cs   ( ram_cs   ),
    .video_cs ( video_cs ),
    .port_cs  ( port_cs  ),
    .snd_cs   ( snd_cs   ),
    .flip_cs  ( flip_cs  ),
    .bank_cs  ( bank_cs  ),
    .bank     ( bank     )
);

jtframe_z80 u_cpu(
    .rst_n   ( ~rst    ),
    .clk     ( clk     ),
    .cen     ( cen     ),
    .wait_n  ( wait_n  ),
    .int_n   ( gated_int_n ),
    .nmi_n   ( 1'b1    ),
    .busrq_n ( busrq_n ),
    .busak_n ( busak_n ),
    .m1_n    ( m1_n    ),
    .mreq_n  ( mreq_n  ),
    .iorq_n  ( iorq_n  ),
    .rd_n    ( rd_n    ),
    .wr_n    ( wr_n    ),
    .rfsh_n  ( rfsh_n  ),
    .halt_n  (         ),
    .A       ( addr    ),
    .din     ( din     ),
    .dout    ( dout    )
);
`else
assign ram_addr = dma_addr;
assign ram_we   = 0;
assign main_addr = 0;
assign main_cs   = 0;
assign addr     = 0;
assign dout     = 0;
assign rd_n     = 1;
assign wr_n     = 1;
assign mreq_n   = 1;
assign busak_n  = busrq_n;
assign video_cs = 0;
assign snd_cs   = 0;
assign flip_cs  = 0;
`endif

endmodule
