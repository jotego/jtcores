/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 7-12-2026 */

// Sound Z80 at 4 MHz, two SN76489 (2 MHz and 4 MHz)
// 0000-7FFF ROM, 8000-9FFF RAM (2kB, mirrored)
// A000 SN #1, C000 SN #2, E000 sound latch
module jtsys1_sound(
    input             rst,
    input             clk,
    input             cen4,
    input             cen2,
    input             sn2_slow,  // SN76489 #2 at 2 MHz (Gardia)
    input             dip_pause,
    input       [8:0] vdump,
    input             hinit,

    input       [7:0] latch,
    input             nmi_n,
    output            ack,
    input             mute,

    output     [14:0] rom_addr,
    output reg        rom_cs,
    input       [7:0] rom_data,
    input             rom_ok,

    output signed [10:0] psg1,
    output signed [10:0] psg2
);
`ifndef NOSOUND
wire        mreq_n, rd_n, wr_n, rfsh_n, int_n, rdy1, rdy2, busy, cen;
wire [15:0] A;
wire [ 7:0] cpu_dout, ram_dout;
wire signed [10:0] snd1, snd2;
reg  [ 7:0] cpu_din;
reg         ram_cs, sn1_cs, sn2_cs, lat_cs, irq, sn_l, hinit_l;

assign rom_addr = A[14:0];
assign ack      = lat_cs & ~rd_n;
assign cen      = cen4 & dip_pause;
assign psg1     = mute ? 11'd0 : snd1;
assign psg2     = mute ? 11'd0 : snd2;
// the SN76489 READY pin drives the Z80 WAIT line
assign busy     = ((sn1_cs|sn2_cs) & ~sn_l) | ~rdy1 | ~rdy2;
assign int_n    = ~irq;

always @* begin
    rom_cs = 0;
    ram_cs = 0;
    sn1_cs = 0;
    sn2_cs = 0;
    lat_cs = 0;
    if( !mreq_n && rfsh_n ) case( A[15:13] )
        0,1,2,3: rom_cs = 1;
        4: ram_cs = 1;
        5: sn1_cs = !wr_n;
        6: sn2_cs = !wr_n;
        7: lat_cs = 1;
    endcase
end

always @(posedge clk) begin
    sn_l    <= sn1_cs | sn2_cs;
    cpu_din <= rom_cs ? rom_data :
               ram_cs ? ram_dout :
               lat_cs ? latch    : 8'hff;
end

// IRQ on lines 32, 96, 160 and 224
always @(posedge clk) begin
    hinit_l <= hinit;
    irq     <= hinit && !hinit_l && vdump[8]==0 && vdump[5:0]==6'h20;
end

jtframe_z80_devwait #(.RECOVERY(1),.CLR_INT(1)) u_cpu(
    .rst_n      ( ~rst      ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .cpu_cen    (           ),
    .int_n      ( int_n     ),
    .nmi_n      ( nmi_n     ),
    .busrq_n    ( 1'b1      ),
    .m1_n       (           ),
    .mreq_n     ( mreq_n    ),
    .iorq_n     (           ),
    .rd_n       ( rd_n      ),
    .wr_n       ( wr_n      ),
    .rfsh_n     ( rfsh_n    ),
    .halt_n     (           ),
    .busak_n    (           ),
    .A          ( A         ),
    .din        ( cpu_din   ),
    .dout       ( cpu_dout  ),
    .rom_cs     ( rom_cs    ),
    .rom_ok     ( rom_ok    ),
    .dev_busy   ( busy      )
);

jtframe_ram #(.AW(11)) u_ram(
    .clk    ( clk           ),
    .cen    ( 1'b1          ),
    .data   ( cpu_dout      ),
    .addr   ( A[10:0]       ),
    .we     ( ram_cs & ~wr_n),
    .q      ( ram_dout      )
);

jt89 u_sn1(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .clk_en ( cen2      ),
    .wr_n   ( wr_n      ),
    .cs_n   ( ~sn1_cs   ),
    .din    ( cpu_dout  ),
    .sound  ( snd1      ),
    .ready  ( rdy1      )
);

jt89 u_sn2(
    .rst    ( rst       ),
    .clk    ( clk       ),
    .clk_en ( sn2_slow ? cen2 : cen4 ),
    .wr_n   ( wr_n      ),
    .cs_n   ( ~sn2_cs   ),
    .din    ( cpu_dout  ),
    .sound  ( snd2      ),
    .ready  ( rdy2      )
);
`else
initial rom_cs = 0;
assign rom_addr = 0;
assign ack      = 0;
assign psg1     = 0;
assign psg2     = 0;
`endif
endmodule
