/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtliblra_sub(
    input             rst, clk, vblank,
    output     [14:1] rom_addr,
    output            rom_cs,
    input             rom_ok,
    input      [15:0] rom_data,
    output     [19:1] ram_addr,
    output     [15:0] ram_din,
    output            ram_cs, ram_we,
    output     [ 1:0] ram_dsn,
    input             ram_ok,
    input      [15:0] ram_data,
    output     [15:0] dout,
    output     [11:1] share_addr,
    output            share_we,
    input      [ 7:0] share_data
);

wire [23:1] addr;
wire [15:0] din;
wire [ 2:0] fc;
wire [ 1:0] dsn;
wire asn, rnw, dtackn, cen, cenb, share_cs, irq_cs, irq;
wire iack = !asn && &fc && addr[3:1]==6 && rnw;
wire mem_cs, mem_ok, compact;
wire [19:1] mem_addr;
wire [15:0] mem_data;
wire busy = (mem_cs && !mem_ok) || (rom_cs && !rom_ok);
reg irq_en;
wire write;

jtframe_edge_pulse u_write(
    .rst   ( rst                      ),
    .clk   ( clk                      ),
    .cen   ( 1'b1                     ),
    .sigin ( !asn && !rnw && !(&dsn)  ),
    .pulse ( write                    )
);

assign rom_addr   = addr[14:1];
assign share_addr = addr[11:1];
assign share_we   = write && share_cs;
always @(posedge clk) begin
    if( rst ) irq_en <= 0;
    else if( write && irq_cs ) irq_en <= ~addr[19];
end

jtframe_edge u_irq(
    .rst    ( rst              ),
    .clk    ( clk              ),
    .edgeof ( vblank && irq_en ),
    .clr    ( iack             ),
    .q      ( irq              )
);

jtliblra_subbus u_bus(
    .addr       ( addr       ),
    .dsn        ( dsn        ),
    .asn        ( asn        ),
    .rnw        ( rnw        ),
    .cpu_space  ( &fc        ),
    .rom_data   ( rom_data   ),
    .ram_data   ( mem_data   ),
    .share_data ( share_data ),
    .din        ( din        ),
    .rom_cs     ( rom_cs     ),
    .ram_cs     ( mem_cs     ),
    .share_cs   ( share_cs   ),
    .irq_cs     ( irq_cs     ),
    .ram_addr   ( mem_addr   ),
    .compact    ( compact    )
);

jtliblra_ram u_ram(
    .clk      ( clk      ),
    .rst      ( rst      ),
    .cs       ( mem_cs   ),
    .compact  ( compact  ),
    .rnw      ( rnw      ),
    .addr     ( mem_addr ),
    .dsn      ( dsn      ),
    .dout     ( dout     ),
    .din      ( mem_data ),
    .ready    ( mem_ok   ),
    .ram_addr ( ram_addr ),
    .ram_cs   ( ram_cs   ),
    .ram_we   ( ram_we   ),
    .ram_dsn  ( ram_dsn  ),
    .ram_din  ( ram_din  ),
    .ram_data ( ram_data ),
    .ram_ok   ( ram_ok   )
);

jtframe_68kdtack_cen u_dtack(
    .rst       ( rst              ),
    .clk       ( clk              ),
    .cpu_cen   ( cen              ),
    .cpu_cenb  ( cenb             ),
    .bus_cs    ( mem_cs || rom_cs ),
    .bus_busy  ( busy             ),
    .bus_legit ( iack             ),
    .bus_ack   ( 1'b0             ),
    .RnW       ( rnw              ),
    .BGACKn    ( 1'b1             ),
    .ASn       ( asn              ),
    .DSn       ( dsn              ),
    .num       ( 4'd1             ),
    .den       ( 5'd8             ),
    .waitn     ( 2'd0             ),
    .DTACKn    ( dtackn           ),
    .fave      (                  ),
    .fworst    (                  )
);

jtframe_m68k u_cpu(
    .clk      ( clk                   ),
    .rst      ( rst                   ),
    .cpu_cen  ( cen                   ),
    .cpu_cenb ( cenb                  ),
    .BERRn    ( 1'b1                  ),
    .VPAn     ( ~iack                 ),
    .BGACKn   ( 1'b1                  ),
    .HALTn    ( 1'b1                  ),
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
