/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtwizdfi_main(
    input             rst, clk,
    input             LVBL, dip_pause,
    output     [23:1] addr,
    output     [15:0] dout,
    output     [ 1:0] dsn,
    output            rnw,
    output            rom_cs, work_cs, prot_cs, pal_cs, pal_copy, priority_we,
    output     [ 1:0] ctl_cs, rs_cs, obj_cs, obj_copy,
    output     [ 3:0] pf_cs,
    input      [15:0] bus_data,
    input             rom_ok, pal_busy,
    input      [ 1:0] obj_busy
);

wire asn;
wire [2:0] fc;
wire iack = !asn && fc == 3'b111;
wire access = !asn && !iack && dsn != 2'b11;
wire wr = access && !rnw;
wire [23:0] byte_addr = {addr, 1'b0};
wire copy_palette = wr && byte_addr == 24'h390008;

assign rom_cs = access && rnw && addr[23:21] == 3'd0;
assign pf_cs[0] = access && addr[23:12] == 12'h200;
assign pf_cs[1] = access && addr[23:12] == 12'h202;
assign pf_cs[2] = access && addr[23:12] == 12'h208;
assign pf_cs[3] = access && addr[23:12] == 12'h20a;
assign rs_cs[0] = access && (byte_addr & 24'hfff800) == 24'h20c000;
assign rs_cs[1] = access && (byte_addr & 24'hfff800) == 24'h20e000;
assign ctl_cs[0] = wr && addr[23:4] == 20'h30000;
assign ctl_cs[1] = wr && addr[23:4] == 20'h31000;
assign priority_we = wr && byte_addr == 24'h320000;
assign obj_cs[0] = access && (byte_addr & 24'hfff800) == 24'h340000;
assign obj_cs[1] = access && (byte_addr & 24'hfff800) == 24'h360000;
assign obj_copy[0] = wr && byte_addr == 24'h350000;
assign obj_copy[1] = wr && byte_addr == 24'h370000;
assign pal_cs = access && (byte_addr & 24'hffe000) == 24'h380000;
assign pal_copy = copy_palette;
assign prot_cs = access && (byte_addr & 24'hffc000) == 24'hfe4000;
assign work_cs = access && byte_addr >= 24'hfdc000 && !prot_cs;

`ifdef SIMSCENE
localparam WRITES = 16404;
reg [39:0] scene [0:WRITES-1];
integer step;

initial $readmemh("wizdfi_scene.hex",scene);
always @(posedge clk) begin
    if (rst) step <= 0;
    else if (step < WRITES) step <= step + 1;
end

assign asn  = rst || step >= WRITES;
assign dsn  = {2{asn}};
assign rnw  = asn;
assign fc   = 3'b001;
assign addr = asn ? 23'd0 : scene[step][39:17];
assign dout = asn ? 16'd0 : scene[step][15:0];
`else
reg [15:0] din;
reg rom_ready;
wire dtackn, cen, cenb, irq;
wire irq_ack = wr && byte_addr == 24'h320004;
wire wait_ram = wr && ((|(obj_cs & obj_busy)) || ((pal_cs || copy_palette) && pal_busy));
wire mem_busy = wait_ram || (rom_cs && !(rom_ok && rom_ready));

always @(posedge clk) begin
    rom_ready <= rom_cs && rom_ok;
    din <= bus_data;
end

jtframe_ff #(
    .EDGE_RESET ( 1'b1 )
) u_irq(
    .clk     ( clk     ),
    .rst     ( rst     ),
    .cen     ( 1'b1    ),
    .din     ( 1'b1    ),
    .q       ( irq     ),
    .qn      (         ),
    .set     ( 1'b0    ),
    .clr     ( irq_ack ),
    .sigedge ( ~LVBL   )
);

jtframe_68kdtack_cen u_dtack(
    .rst       ( rst                ),
    .clk       ( clk                ),
    .cpu_cen   ( cen                ),
    .cpu_cenb  ( cenb               ),
    .bus_cs    ( rom_cs || wait_ram ),
    .bus_busy  ( mem_busy           ),
    .bus_legit ( iack               ),
    .bus_ack   ( 1'b0               ),
    .BGACKn    ( 1'b1               ),
    .RnW       ( rnw                ),
    .ASn       ( asn                ),
    .DSn       ( dsn                ),
    .num       ( 4'd1               ),
    .den       ( 5'd4               ),
    .waitn     ( 2'd0               ),
    .DTACKn    ( dtackn             ),
    .fave      (                    ),
    .fworst    (                    )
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

`endif

endmodule
