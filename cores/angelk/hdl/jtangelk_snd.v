/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jtangelk_snd(
    input          rst, clk, cen, pause_n,
    output [14:0]  rom_addr,
    output         rom_cs,
    input  [ 7:0]  rom_data,
    input          rom_ok,
    output [10:0]  ram_addr,
    output [ 7:0]  dout,
    input  [ 7:0]  ram_data,
    output         ram_we,
    input  [ 1:0]  main_mail_addr,
    input  [ 7:0]  main_mail_data,
    input          main_mail_we,
    output [ 7:0]  main_mail_q,
    output [ 9:0]  psg0, psg1,
    output signed [15:0] fm0, fm1
);

wire [15:0] addr;
wire        cpu_cen, mreq_n, iorq_n, m1_n, rfsh_n, rd_n, wr_n, irq_n;
wire        io_cycle = !iorq_n && m1_n;
wire        ram_cs = !mreq_n && rfsh_n && addr[15:11] == 5'b10000;
wire        ym0_cs = io_cycle && addr[7:1] == 7'h00;
wire        ym1_cs = io_cycle && addr[7:1] == 7'h20;
wire        mailbox_cs = io_cycle && addr[7:2] == 6'h20;
wire [ 7:0] ym0_q, ym1_q;
reg  [ 7:0] main_to_sound[0:3], sound_to_main[0:3];
reg  [ 7:0] din;
integer slot;

assign rom_addr = addr[14:0];
assign rom_cs = !mreq_n && rfsh_n && !rd_n && !addr[15];
assign ram_addr = addr[10:0];
assign ram_we = ram_cs && !wr_n && cpu_cen;
assign main_mail_q = sound_to_main[main_mail_addr];

always @* begin
    case (1'b1)
        rom_cs:     din = rom_data;
        ram_cs:     din = ram_data;
        ym0_cs:     din = ym0_q;
        ym1_cs:     din = ym1_q;
        mailbox_cs: din = main_to_sound[addr[1:0]];
        default:    din = 8'hff;
    endcase
end

always @(posedge clk) begin
    if (rst) begin
        for (slot=0; slot<4; slot=slot+1) begin
            main_to_sound[slot] <= 0;
            sound_to_main[slot] <= 0;
        end
    end else begin
        if (main_mail_we) main_to_sound[main_mail_addr] <= main_mail_data;
        if (mailbox_cs && !wr_n && cpu_cen) sound_to_main[addr[1:0]] <= dout;
    end
end

jtframe_z80_romwait u_cpu(
    .rst_n   ( ~rst           ),
    .clk     ( clk            ),
    .cen     ( cen && pause_n ),
    .cpu_cen ( cpu_cen        ),
    .int_n   ( irq_n          ),
    .nmi_n   ( 1'b1           ),
    .busrq_n ( 1'b1           ),
    .m1_n    ( m1_n           ),
    .mreq_n  ( mreq_n         ),
    .iorq_n  ( iorq_n         ),
    .rd_n    ( rd_n           ),
    .wr_n    ( wr_n           ),
    .rfsh_n  ( rfsh_n         ),
    .halt_n  (                ),
    .busak_n (                ),
    .A       ( addr           ),
    .din     ( din            ),
    .dout    ( dout           ),
    .rom_cs  ( rom_cs         ),
    .rom_ok  ( rom_ok         )
);

jt03 u_ym0(
    .rst        ( rst     ),
    .clk        ( clk     ),
    .cen        ( cen     ),
    .din        ( dout    ),
    .addr       ( addr[0] ),
    .cs_n       ( ~ym0_cs ),
    .wr_n       ( wr_n    ),
    .dout       ( ym0_q   ),
    .irq_n      ( irq_n   ),
    .IOA_in     ( 8'hff   ),
    .IOB_in     ( 8'hff   ),
    .IOA_out    (         ),
    .IOB_out    (         ),
    .IOA_oe     (         ),
    .IOB_oe     (         ),
    .psg_A      (         ),
    .psg_B      (         ),
    .psg_C      (         ),
    .fm_snd     ( fm0     ),
    .psg_snd    ( psg0    ),
    .snd        (         ),
    .snd_sample (         ),
    .debug_view (         )
);

jt03 u_ym1(
    .rst        ( rst     ),
    .clk        ( clk     ),
    .cen        ( cen     ),
    .din        ( dout    ),
    .addr       ( addr[0] ),
    .cs_n       ( ~ym1_cs ),
    .wr_n       ( wr_n    ),
    .dout       ( ym1_q   ),
    .irq_n      (         ),
    .IOA_in     ( 8'hff   ),
    .IOB_in     ( 8'hff   ),
    .IOA_out    (         ),
    .IOB_out    (         ),
    .IOA_oe     (         ),
    .IOB_oe     (         ),
    .psg_A      (         ),
    .psg_B      (         ),
    .psg_C      (         ),
    .fm_snd     ( fm1     ),
    .psg_snd    ( psg1    ),
    .snd        (         ),
    .snd_sample (         ),
    .debug_view (         )
);

endmodule
