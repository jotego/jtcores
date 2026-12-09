/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 08-12-2026 */

module jtdietgo_main(
    input             rst, clk,
    input             LVBL, dip_pause,
    output     [23:1] addr,
    output     [15:0] dout,
    output     [ 1:0] dsn,
    output            rnw,
    output     [18:1] rom_addr,
    output            rom_cs, work_cs, sprite_cs, pal_cs, prot_cs,
    output            ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs,
    output            obj_copy,
    input      [15:0] rom_data, work_data, sprite_data, pal_data, prot_data,
    input             rom_ok, obj_busy
);

wire asn, dtackn, cen, cenb, irq;
wire [2:0] fc;
wire iack = !asn && fc == 3'b111;
wire access = !asn && !iack && dsn != 2'b11;
wire write_cycle = access && !rnw;
wire sprite_wait = sprite_cs && write_cycle && obj_busy;
wire mem_cs = rom_cs || sprite_wait;
wire mem_busy = sprite_wait || (rom_cs && !(rom_ok && rom_ready));
wire [15:0] decrypted;
reg [15:0] din;
reg rom_ready;

assign rom_cs    = access && rnw && addr[23:19] == 5'h00;
assign ctl_cs    = write_cycle && addr[23:4]  == 20'h20000;
assign pf1_cs    = write_cycle && addr[23:13] == 11'h108;
assign pf2_cs    = write_cycle && addr[23:13] == 11'h109;
assign rs1_cs    = write_cycle && addr[23:11] == 13'h440;
assign rs2_cs    = write_cycle && addr[23:11] == 13'h444;
assign sprite_cs = access && addr[23:11] == 13'h500;
assign pal_cs    = access && addr[23:12] == 12'h300 && addr[11:10] != 2'b11;
assign prot_cs   = access && addr[23:14] == 10'h0d0;
assign work_cs   = access && addr[23:16] == 8'h38;
assign obj_copy  = write_cycle && !dsn[0] && addr == 23'h120000 && dout[0];

always @(posedge clk) begin
    rom_ready <= rom_cs && rom_ok;
    case (1'b1)
        rom_cs:    din <= decrypted;
        work_cs:   din <= work_data;
        sprite_cs: din <= sprite_data;
        pal_cs:    din <= pal_data;
        prot_cs:   din <= prot_data;
        default:   din <= 16'h0000;
    endcase
end

jtdietgo_deco102 u_deco102(
    .cpu_addr  ( addr[18:1]     ),
    .opcode    ( fc[1:0]==2'b10 ),
    .encrypted ( rom_data       ),
    .rom_addr  ( rom_addr       ),
    .decrypted ( decrypted      )
);

jtframe_ff #(
    .EDGE_RESET ( 1'b1 )
) u_vblank_irq(
    .clk     ( clk   ),
    .rst     ( rst   ),
    .cen     ( 1'b1  ),
    .din     ( 1'b1  ),
    .q       ( irq   ),
    .qn      (       ),
    .set     ( 1'b0  ),
    .clr     ( iack  ),
    .sigedge ( ~LVBL )
);

jtframe_68kdtack_cen u_dtack(
    .rst       ( rst                  ),
    .clk       ( clk                  ),
    .cpu_cen   ( cen                  ),
    .cpu_cenb  ( cenb                 ),
    .bus_cs    ( mem_cs               ),
    .bus_busy  ( mem_busy             ),
    .bus_legit ( iack                 ),
    .bus_ack   ( 1'b0                 ),
    .BGACKn    ( 1'b1                 ),
    .RnW       ( rnw                  ),
    .ASn       ( asn                  ),
    .DSn       ( dsn                  ),
    .num       ( 4'd1                 ),
    .den       ( 5'd4                 ),
    .waitn     ( 2'd0                 ),
    .DTACKn    ( dtackn               ),
    .fave      (                      ),
    .fworst    (                      )
);

jtframe_m68k u_cpu(
    .rst      ( rst                   ),
    .clk      ( clk                   ),
    .cpu_cen  ( cen                   ),
    .cpu_cenb ( cenb                  ),
    .BERRn    ( 1'b1                  ),
    .VPAn     ( !iack                 ),
    .BGACKn   ( 1'b1                  ),
    .HALTn    ( dip_pause             ),
    .RESETn   (                       ),
    .eab      ( addr                  ),
    .ASn      ( asn                   ),
    .LDSn     ( dsn[0]                ),
    .UDSn     ( dsn[1]                ),
    .eRWn     ( rnw                   ),
    .DTACKn   ( dtackn || iack        ),
    .iEdb     ( din                   ),
    .oEdb     ( dout                  ),
    .BRn      ( 1'b1                  ),
    .BGn      (                       ),
    .IPLn     ( irq ? 3'b001 : 3'b111 ),
    .FC       ( fc                    )
);

endmodule
