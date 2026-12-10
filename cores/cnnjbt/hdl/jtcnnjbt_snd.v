/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 09-12-2026 */

module jtcnnjbt_snd(
    input                rst, clk,
    input                cen_z80, cen_opm, cen_oki,
    input                latch_wr,
    input         [ 7:0] latch_data,
    output        [14:0] rom_addr,
    output               rom_cs,
    input         [ 7:0] rom_data,
    input                rom_ok,
    output        [10:0] ram_addr,
    output        [ 7:0] ram_din,
    input         [ 7:0] ram_dout,
    output               ram_we,
    output        [17:0] oki_addr,
    output               oki_cs,
    input         [ 7:0] oki_data,
    input                oki_ok,
    output signed [15:0] opm_l, opm_r,
    output signed [13:0] pcm
);

wire [15:0] addr;
wire [ 7:0] opm_stat, oki_stat;
wire        mreq_n, rfsh_n, rd_n, wr_n, irq_n;
wire        mem = !mreq_n && rfsh_n;
wire        ram_cs = mem && addr[15:11]==5'h10;
wire        opm_cs = mem && addr[15:1]==15'h4400;
wire        oki_reg = mem && addr==16'h9800;
wire        latch_rd = mem && !rd_n && addr==16'ha000;

reg [7:0] latch;
reg       pending, opm_half;
reg [7:0] din;

assign rom_addr = addr[14:0];
assign rom_cs   = mem && !rd_n && !addr[15];
assign ram_addr = addr[10:0];
assign ram_we   = ram_cs && !wr_n;
assign oki_cs   = 1'b1;

always @(posedge clk) begin
    if( rst ) begin
        latch    <= 0;
        pending  <= 0;
        opm_half <= 0;
    end else begin
        if( latch_rd ) pending <= 0;
        if( latch_wr ) begin
            latch   <= latch_data;
            pending <= 1;
        end
        if( cen_opm ) opm_half <= ~opm_half;
    end
end

always @* begin
    case( 1'b1 )
        rom_cs:   din = rom_data;
        ram_cs:   din = ram_dout;
        opm_cs:   din = opm_stat;
        oki_reg:  din = oki_stat;
        latch_rd: din = latch;
        default:  din = 8'hff;
    endcase
end

jtframe_z80_romwait u_cpu(
    .rst_n   ( ~rst     ),
    .clk     ( clk      ),
    .cen     ( cen_z80  ),
    .cpu_cen (          ),
    .int_n   ( irq_n    ),
    .nmi_n   ( ~pending ),
    .busrq_n ( 1'b1     ),
    .m1_n    (          ),
    .mreq_n  ( mreq_n   ),
    .iorq_n  (          ),
    .rd_n    ( rd_n     ),
    .wr_n    ( wr_n     ),
    .rfsh_n  ( rfsh_n   ),
    .halt_n  (          ),
    .busak_n (          ),
    .A       ( addr     ),
    .din     ( din      ),
    .dout    ( ram_din  ),
    .rom_cs  ( rom_cs   ),
    .rom_ok  ( rom_ok   )
);

jt51 u_opm(
    .rst    ( rst                 ),
    .clk    ( clk                 ),
    .cen    ( cen_opm             ),
    .cen_p1 ( cen_opm && opm_half ),
    .cs_n   ( ~opm_cs             ),
    .wr_n   ( wr_n                ),
    .a0     ( addr[0]             ),
    .din    ( ram_din             ),
    .dout   ( opm_stat            ),
    .ct1    (                     ),
    .ct2    (                     ),
    .irq_n  ( irq_n               ),
    .sample (                     ),
    .left   (                     ),
    .right  (                     ),
    .xleft  ( opm_l               ),
    .xright ( opm_r               )
);

jt6295 u_pcm(
    .rst      ( rst              ),
    .clk      ( clk              ),
    .cen      ( cen_oki          ),
    .ss       ( 1'b1             ),
    .wrn      ( wr_n || !oki_reg ),
    .din      ( ram_din          ),
    .dout     ( oki_stat         ),
    .rom_addr ( oki_addr         ),
    .rom_data ( oki_data         ),
    .rom_ok   ( oki_ok           ),
    .sound    ( pcm              ),
    .sample   (                  )
);

endmodule
