/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_main #(
    parameter [2:0] IRQ_LEVEL = 3'd6
)(
    input             rst,
    input             clk,
    input             LVBL,
    input             run,
    input             rom_cs,
    input             rom_ok,
    input      [15:0] cpu_din,
    output     [23:1] cpu_addr,
    output     [15:0] cpu_dout,
    output            cpu_rd,
    output     [ 1:0] cpu_we
);

wire       cpu_cen, cpu_cenb, asn, rnw, dtackn, vblank_irq, write_pulse;
wire [1:0] dsn;
wire [2:0] fc;
wire       irq_ack = !asn && rnw && fc == 3'd7 && cpu_addr[3:1] == IRQ_LEVEL;
wire       bus_cyc = !rst && !asn && !(&dsn) && fc != 3'd7;

assign cpu_rd = bus_cyc && rnw;
assign cpu_we = write_pulse ? ~dsn : 2'b00;

jtframe_edge u_vblank_irq(
    .rst    ( rst         ),
    .clk    ( clk         ),
    .edgeof ( !LVBL & run ),
    .clr    ( irq_ack     ),
    .q      ( vblank_irq  )
);

jtframe_edge_pulse u_write(
    .rst   ( rst             ),
    .clk   ( clk             ),
    .cen   ( 1'b1            ),
    .sigin ( bus_cyc && !rnw ),
    .pulse ( write_pulse     )
);

jtframe_68kdtack_cen #(
    .W ( 12 )
) u_dtack(
    .rst       ( rst      ),
    .clk       ( clk      ),
    .cpu_cen   ( cpu_cen  ),
    .cpu_cenb  ( cpu_cenb ),
    .bus_cs    ( rom_cs   ),
    .bus_busy  ( !rom_ok  ),
    .bus_legit ( irq_ack  ),
    .bus_ack   ( 1'b0     ),
    .RnW       ( rnw      ),
    .BGACKn    ( 1'b1     ),
    .ASn       ( asn      ),
    .DSn       ( dsn      ),
    .num       ( 11'd416  ),
    .den       ( 12'd2775 ),
    .waitn     ( 2'd0     ),
    .DTACKn    ( dtackn   ),
    .fave      (          ),
    .fworst    (          )
);

jtframe_m68k u_cpu(
    .clk      ( clk                            ),
    .rst      ( rst                            ),
    .cpu_cen  ( cpu_cen                        ),
    .cpu_cenb ( cpu_cenb                       ),
    .BERRn    ( 1'b1                           ),
    .VPAn     ( !irq_ack                       ),
    .BGACKn   ( 1'b1                           ),
    .HALTn    ( 1'b1                           ),
    .RESETn   (                                ),
    .eab      ( cpu_addr                       ),
    .ASn      ( asn                            ),
    .LDSn     ( dsn[0]                         ),
    .UDSn     ( dsn[1]                         ),
    .eRWn     ( rnw                            ),
    .DTACKn   ( dtackn                         ),
    .iEdb     ( cpu_din                        ),
    .oEdb     ( cpu_dout                       ),
    .BRn      ( 1'b1                           ),
    .BGn      (                                ),
    .IPLn     ( vblank_irq ? ~IRQ_LEVEL : 3'd7 ),
    .FC       ( fc                             )
);

endmodule
