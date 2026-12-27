/* SPDX-FileCopyrightText: 2026 Chris Watson
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 4-11-2026 */

module jtbombjack_sound(
    input              rst,
    input              clk,
    input              cen_3,
    input              psg_cen,
    input              VS,

    input              latch_we,
    input       [ 7:0] main_dout,

    output      [13:0] rom_addr,
    output reg         rom_cs,
    input       [ 7:0] rom_data,
    input              rom_ok,

    output reg  [10:0] psg0,
    output reg  [10:0] psg1,
    output reg  [10:0] psg2
);
`ifndef NOSOUND
wire [15:0] A;
wire [ 7:0] cpu_dout, ram_dout, psg0_dout, psg1_dout, psg2_dout,
            psg0a, psg0b, psg0c, psg1a, psg1b, psg1c, psg2a, psg2b, psg2c,
            ioa0, ioa1, ioa2, ioa0_out, ioa1_out, ioa2_out;
wire        mreq_n, iorq_n, rd_n, wr_n, rfsh_n, nmi_n,
            ioa0_oe, ioa1_oe, ioa2_oe;
reg  [ 7:0] cpu_din, latch;
reg  [ 2:0] psg_cs;
reg         sram_cs, latch_cs, latch_rd, latch_rd_l;
wire [ 2:0] bdir, bc1;

assign rom_addr = A[13:0];
assign bdir     = psg_cs & {3{~wr_n}};
assign bc1      = psg_cs & {3{~rd_n | (~wr_n & ~A[0])}};
assign ioa0     = ioa0_oe ? ioa0_out : 8'hff;
assign ioa1     = ioa1_oe ? ioa1_out : 8'hff;
assign ioa2     = ioa2_oe ? ioa2_out : 8'hff;

always @* begin
    rom_cs   = 0;
    sram_cs  = 0;
    latch_cs = 0;
    if( !mreq_n && rfsh_n ) case( A[14:13] )
        0,1: rom_cs   = 1;
        2:   sram_cs  = 1;
        3:   latch_cs = 1;
    endcase
    psg_cs = 0;
    if( !iorq_n ) case( {A[7],A[4]} )
        0: psg_cs[0] = 1;
        1: psg_cs[1] = 1;
        2: psg_cs[2] = 1;
        default:;
    endcase
    latch_rd = latch_cs & ~rd_n;
    cpu_din = rom_cs    ? rom_data  :
              sram_cs   ? ram_dout  :
              latch_cs  ? latch     :
              psg_cs[0] ? psg0_dout :
              psg_cs[1] ? psg1_dout :
              psg_cs[2] ? psg2_dout : 8'hff;
end

always @(posedge clk) begin
    if( rst ) begin
        latch      <= 0;
        latch_rd_l <= 0;
    end else begin
        latch_rd_l <= latch_rd;
        if( latch_we ) latch <= main_dout;
        if( latch_rd_l && !latch_rd ) latch <= 0;
    end
end

function [6:0] gain( input [1:0] sw );
    case( sw )
        0: gain = 7'd18;
        1: gain = 7'd37;
        2: gain = 7'd53;
        3: gain = 7'd63;
    endcase
endfunction

function [10:0] mix( input [7:0] a, b, c, input [5:0] sw );
    reg [16:0] sum;
    begin
        sum = a*gain(sw[1:0]) + b*gain(sw[3:2]) + c*gain(sw[5:4]);
        mix = sum[16:6];
    end
endfunction

always @(posedge clk) begin
    psg0 <= mix( psg0a, psg0b, psg0c, ioa0[5:0] );
    psg1 <= mix( psg1a, psg1b, psg1c, ioa1[5:0] );
    psg2 <= mix( psg2a, psg2b, psg2c, ioa2[5:0] );
end

jtframe_edge #(.QSET(0)) u_nmi(
    .rst    ( rst      ),
    .clk    ( clk      ),
    .edgeof ( ~VS      ),
    .clr    ( latch_cs ),
    .q      ( nmi_n    )
);

jt49_bus u_psg0(
    .rst_n   ( ~rst      ),
    .clk     ( clk       ),
    .clk_en  ( psg_cen   ),
    .bdir    ( bdir[0]   ),
    .bc1     ( bc1[0]    ),
    .din     ( cpu_dout  ),
    .sel     ( 1'b1      ),
    .dout    ( psg0_dout ),
    .sound   (           ),
    .sample  (           ),
    .A       ( psg0a     ),
    .B       ( psg0b     ),
    .C       ( psg0c     ),
    .IOA_in  ( 8'hff     ),
    .IOA_out ( ioa0_out  ),
    .IOA_oe  ( ioa0_oe   ),
    .IOB_in  ( 8'd0      ),
    .IOB_out (           ),
    .IOB_oe  (           )
);

jt49_bus u_psg1(
    .rst_n   ( ~rst      ),
    .clk     ( clk       ),
    .clk_en  ( psg_cen   ),
    .bdir    ( bdir[1]   ),
    .bc1     ( bc1[1]    ),
    .din     ( cpu_dout  ),
    .sel     ( 1'b1      ),
    .dout    ( psg1_dout ),
    .sound   (           ),
    .sample  (           ),
    .A       ( psg1a     ),
    .B       ( psg1b     ),
    .C       ( psg1c     ),
    .IOA_in  ( 8'hff     ),
    .IOA_out ( ioa1_out  ),
    .IOA_oe  ( ioa1_oe   ),
    .IOB_in  ( 8'd0      ),
    .IOB_out (           ),
    .IOB_oe  (           )
);

jt49_bus u_psg2(
    .rst_n   ( ~rst      ),
    .clk     ( clk       ),
    .clk_en  ( psg_cen   ),
    .bdir    ( bdir[2]   ),
    .bc1     ( bc1[2]    ),
    .din     ( cpu_dout  ),
    .sel     ( 1'b1      ),
    .dout    ( psg2_dout ),
    .sound   (           ),
    .sample  (           ),
    .A       ( psg2a     ),
    .B       ( psg2b     ),
    .C       ( psg2c     ),
    .IOA_in  ( 8'hff     ),
    .IOA_out ( ioa2_out  ),
    .IOA_oe  ( ioa2_oe   ),
    .IOB_in  ( 8'd0      ),
    .IOB_out (           ),
    .IOB_oe  (           )
);

jtframe_sysz80 #(.RAM_AW(11)) u_cpu(
    .rst_n    ( ~rst     ),
    .clk      ( clk      ),
    .cen      ( cen_3    ),
    .cpu_cen  (          ),
    .int_n    ( 1'b1     ),
    .nmi_n    ( nmi_n    ),
    .busrq_n  ( 1'b1     ),
    .m1_n     (          ),
    .mreq_n   ( mreq_n   ),
    .iorq_n   ( iorq_n   ),
    .rd_n     ( rd_n     ),
    .wr_n     ( wr_n     ),
    .rfsh_n   ( rfsh_n   ),
    .halt_n   (          ),
    .busak_n  (          ),
    .A        ( A        ),
    .cpu_din  ( cpu_din  ),
    .cpu_dout ( cpu_dout ),
    .ram_dout ( ram_dout ),
    .ram_cs   ( sram_cs  ),
    .rom_cs   ( rom_cs   ),
    .rom_ok   ( rom_ok   )
);
`else
assign rom_addr = 0;
initial begin
    rom_cs = 0;
    psg0   = 0;
    psg1   = 0;
    psg2   = 0;
end
`endif
endmodule
