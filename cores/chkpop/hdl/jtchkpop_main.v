/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 1-12-2026 */

module jtchkpop_main(
    input                rst, clk, cen3, cen1p5, cen_mcu,
    input                lvbl, dip_pause,
    input        [ 5:0]  joy1, joy2,
    input        [ 1:0]  start, coin,
    input                service, tilt,
    input        [23:0]  dipsw,
    output reg   [ 7:0]  gfxmode,
    output       [ 7:0]  cpu_dout,
    output       [10:0]  wram_addr, mcu_addr,
    output       [ 9:0]  txram_addr,
    output       [ 7:0]  objram_addr,
    output               wram_we, txram_we, objram_we,
    input        [ 7:0]  wram_data, txram_data, objram_data, mcu_data,
    output       [ 9:0]  psg0, psg1,
    output       [15:0]  main_addr,
    output               main_cs,
    input        [ 7:0]  main_data,
    input                main_ok,
    output       [14:1]  bmap_addr,
    output               bmap_cs, bmap_we,
    output       [15:0]  bmap_din,
    output       [ 1:0]  bmap_dsn,
    input        [15:0]  bmap_data,
    input                bmap_ok
);

wire [15:0] a;
wire [ 7:0] mcu_reply, ay0_dout, ay1_dout;
wire        ay0_cs, ay1_cs;
wire        mem_rd, mem_wr, wr, rd;
wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n, cpu_cen, int_n;
wire        wram_cs, txram_cs, objram_cs, mcu_cs, mcu_ready, mcu_pending;
reg  [ 7:0] cpu_din;
reg         last_rd, last_wr;

assign mem_rd = !rst && !mreq_n && rfsh_n && !rd_n;
assign mem_wr = !rst && !mreq_n && rfsh_n && !wr_n;
assign rd     = mem_rd && !last_rd;
assign wr     = mem_wr && !last_wr;

always @(posedge clk) begin
    last_rd <= mem_rd;
    last_wr <= mem_wr;
end

assign main_addr   = a;
assign main_cs     = mem_rd && (a < 16'h8000 || a[15:13]==3'b101);
assign wram_cs     = a[15:11]==5'b10000;
assign txram_cs    = a[15:10]==6'b100100;
assign objram_cs   = a[15:8]==8'h98;
assign mcu_cs      = a==16'h8800;
assign ay0_cs      = a[15:1]==15'h4402;
assign ay1_cs      = a[15:1]==15'h4403;
assign wram_addr   = a[10:0];
assign txram_addr  = a[9:0];
assign objram_addr = a[7:0];
assign wram_we     = wr && wram_cs;
assign txram_we    = wr && txram_cs;
assign objram_we   = wr && objram_cs;

assign bmap_cs   = (mem_rd || mem_wr) && a[15:14]==2'b11;
assign bmap_addr = {a[12:0],gfxmode[2]};
assign bmap_din  = {2{cpu_dout}};
assign bmap_dsn  = {~a[13],a[13]};
assign bmap_we   = mem_wr;

always @(posedge clk) begin
    if( rst ) gfxmode <= 0;
    else if( wr && a==16'h880c ) gfxmode <= cpu_dout;
end

always @* begin
    cpu_din = 8'hff;
    if( !m1_n && !iorq_n ) cpu_din = 8'hff;
    else if( main_cs   ) cpu_din = main_data;
    else if( wram_cs   ) cpu_din = wram_data;
    else if( txram_cs  ) cpu_din = txram_data;
    else if( objram_cs ) cpu_din = objram_data;
    else if( bmap_cs   ) cpu_din = a[13] ? bmap_data[15:8] : bmap_data[7:0];
    else if( ay0_cs    ) cpu_din = ay0_dout;
    else if( ay1_cs    ) cpu_din = ay1_dout;
    else case( a )
        16'h8800: cpu_din = mcu_reply;
        16'h8801: cpu_din = {6'b0,mcu_pending,mcu_ready};
        16'h8808: cpu_din = dipsw[23:16];
        16'h8809: cpu_din = {2'b11,joy1[5:4],joy1[3:2],joy1[0],joy1[1]};
        16'h880a: cpu_din = {tilt,service,start,coin,2'b11};
        16'h880b: cpu_din = {2'b11,joy2[5:4],joy2[3:2],joy2[0],joy2[1]};
        16'h880c: cpu_din = gfxmode;
        default:;
    endcase
end

jtframe_ff #(
    .EDGE_RESET ( 1'b1 )
) u_vblank_irq(
    .clk     ( clk                 ),
    .rst     ( rst                 ),
    .cen     ( 1'b1                ),
    .din     ( dip_pause || !int_n ),
    .q       (                     ),
    .qn      ( int_n               ),
    .set     ( 1'b0                ),
    .clr     ( !m1_n && !iorq_n    ),
    .sigedge ( !lvbl               )
);

jtframe_z80 u_cpu(
    .rst_n   ( !rst     ),
    .clk     ( clk      ),
    .cen     ( cpu_cen  ),
    .wait_n  ( 1'b1     ),
    .int_n   ( int_n    ),
    .nmi_n   ( 1'b1     ),
    .busrq_n ( 1'b1     ),
    .m1_n    ( m1_n     ),
    .mreq_n  ( mreq_n   ),
    .iorq_n  ( iorq_n   ),
    .rd_n    ( rd_n     ),
    .wr_n    ( wr_n     ),
    .rfsh_n  ( rfsh_n   ),
    .halt_n  (          ),
    .busak_n (          ),
    .A       ( a        ),
    .din     ( cpu_din  ),
    .dout    ( cpu_dout )
);

jtframe_z80wait #(
    .DEVCNT   ( 1 ),
    .RECOVERY ( 0 )
) u_wait(
    .rst_n    ( !rst                ),
    .clk      ( clk                 ),
    .cen_in   ( cen3                ),
    .cen_out  ( cpu_cen             ),
    .gate     (                     ),
    .mreq_n   ( mreq_n              ),
    .iorq_n   ( iorq_n              ),
    .busak_n  ( 1'b1                ),
    .dev_busy ( bmap_cs && !bmap_ok ),
    .rom_cs   ( main_cs             ),
    .rom_ok   ( main_ok             )
);

jtchkpop_mcu u_mcu(
    .rst      ( rst          ),
    .clk      ( clk          ),
    .cen      ( cen_mcu      ),
    .rd       ( rd && mcu_cs ),
    .wr       ( wr && mcu_cs ),
    .cpu_dout ( cpu_dout     ),
    .reply    ( mcu_reply    ),
    .ready    ( mcu_ready    ),
    .pending  ( mcu_pending  ),
    .rom_addr ( mcu_addr     ),
    .rom_data ( mcu_data     )
);

jt49_bus u_ay0(
    .rst_n   ( !rst                                ),
    .clk     ( clk                                 ),
    .clk_en  ( cen1p5                              ),
    .bdir    ( ay0_cs && wr                        ),
    .bc1     ( ay0_cs && (mem_rd || (wr && !a[0])) ),
    .din     ( cpu_dout                            ),
    .sel     ( 1'b1                                ),
    .dout    ( ay0_dout                            ),
    .sound   ( psg0                                ),
    .A       (                                     ),
    .B       (                                     ),
    .C       (                                     ),
    .sample  (                                     ),
    .IOA_in  ( dipsw[7:0]                          ),
    .IOA_out (                                     ),
    .IOA_oe  (                                     ),
    .IOB_in  ( dipsw[15:8]                         ),
    .IOB_out (                                     ),
    .IOB_oe  (                                     )
);

jt49_bus u_ay1(
    .rst_n   ( !rst                                ),
    .clk     ( clk                                 ),
    .clk_en  ( cen1p5                              ),
    .bdir    ( ay1_cs && wr                        ),
    .bc1     ( ay1_cs && (mem_rd || (wr && !a[0])) ),
    .din     ( cpu_dout                            ),
    .sel     ( 1'b1                                ),
    .dout    ( ay1_dout                            ),
    .sound   ( psg1                                ),
    .A       (                                     ),
    .B       (                                     ),
    .C       (                                     ),
    .sample  (                                     ),
    .IOA_in  ( 8'hff                               ),
    .IOA_out (                                     ),
    .IOA_oe  (                                     ),
    .IOB_in  ( 8'hff                               ),
    .IOB_out (                                     ),
    .IOB_oe  (                                     )
);

endmodule
