/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 09-12-2026 */

module jtcnnjbt_main(
    input             rst, clk,
    input             dip_pause,
    input             LHBL, LVBL,
    input      [ 8:0] vdump,
    input      [ 5:0] joystick1, joystick2,
    input      [ 1:0] start, coin,
    input             service,
    input      [15:0] dipsw,
    output     [23:1] addr,
    output     [15:0] dout,
    output     [ 1:0] dsn,
    output            rnw,
    output            rom_cs, work_cs,
    input             rom_ok, work_ok,
    input      [15:0] rom_data, work_data,
    output            pf0_cs, pf1_cs, pal_cs, obj_cs,
    input      [15:0] pf0_data, pf1_data, pal_data, obj_data,
    input             obj_busy,
    output            obj_copy, snd_wr
);

wire asn, udn, ldn, dtackn, cen, cenb;
wire [ 2:0] fc, ipln;
wire        iack = !asn && &fc;
wire        access = !asn && !iack && !(udn && ldn);
wire        rd = access && rnw;
wire        wr = access && !rnw;
wire        obj_select = access && addr[23:11] == 13'h270;
wire        obj_wait = obj_select && wr && obj_busy;
wire        irq_cs = access && !ldn && addr[23:3] == 21'h32000;
wire        latch_cs = wr && !ldn && addr == 23'h0bff95;
wire        dip_cs = rd && addr == 23'h0bff91;
wire        system_cs = rd && addr == 23'h0bff94;
wire        inputs_cs = rd && addr == 23'h0bff96;
wire        mem_cs = rom_cs || work_cs || obj_wait;
wire        mem_ok = work_cs ? work_ok : rom_ok;
wire [15:0] irq_data;
wire        vbl_ack, vbl_irq;
reg         latch_l, ok_l;
reg  [15:0] din;

assign dsn      = {udn, ldn};
assign rom_cs   = rd && addr[23:20] == 0 && addr[19:18] != 2'b11;
assign work_cs  = access && addr[23:15] == 9'h30;
assign obj_cs   = obj_select && !obj_wait;
assign obj_copy = wr && addr == 23'h0da000;
assign pal_cs   = access && addr[23:13] == 11'hce;
assign snd_wr   = latch_cs && !latch_l;

wire pf_data = addr[15:12] == 4'h4 || addr[15:12] == 4'h6;
wire pf_ctrl = wr && addr[15:4] == 0;
wire pf_rs1  = addr[15:11] == 5'h18;
wire pf_rs2  = addr[15:11] == 5'h1c;
assign pf0_cs = access && addr[23:16] == 8'h14 && (pf_data || pf_ctrl || (wr && pf_rs1) || pf_rs2);
assign pf1_cs = access && addr[23:16] == 8'h15 && (pf_data || pf_ctrl || pf_rs1 || pf_rs2);

always @(posedge clk) begin
    latch_l <= !rst && latch_cs;
    ok_l    <= !rst && mem_ok;
    case (1'b1)
        rom_cs:   din <= rom_data;
        work_cs:  din <= work_data;
        obj_cs:   din <= obj_data;
        pal_cs:   din <= pal_data;
        pf0_cs:   din <= pf0_data;
        pf1_cs:   din <= pf1_data;
        dip_cs:   din <= dipsw;
        system_cs:din <= {12'hfff, ~LVBL, service, coin};
        inputs_cs:din <= {start[1], 1'b1, joystick2, start[0], 1'b1, joystick1};
        irq_cs:   din <= irq_data;
        default:  din <= 16'hffff;
    endcase
end

jtframe_ff #(
    .EDGE_RESET ( 1'b1 )
) u_vblank(
    .clk     ( clk     ),
    .rst     ( rst     ),
    .cen     ( 1'b1    ),
    .din     ( 1'b1    ),
    .q       ( vbl_irq ),
    .qn      (         ),
    .set     ( 1'b0    ),
    .clr     ( vbl_ack ),
    .sigedge ( ~LVBL   )
);

jtdeco_irq u_irq(
    .rst      ( rst               ),
    .clk      ( clk               ),
    .en       ( 1'b1              ),
    .cs       ( irq_cs            ),
    .addr     ( {1'b0, addr[2:1]} ),
    .cpu_dout ( dout              ),
    .RnW      ( rnw               ),
    .vdump    ( vdump             ),
    .LHBL     ( LHBL              ),
    .LVBL     ( LVBL              ),
    .vbl_irq  ( vbl_irq           ),
    .vbl_ack  ( vbl_ack           ),
    .IPLn     ( ipln              ),
    .dout     ( irq_data          )
);

jtframe_68kdtack_cen #(
    .W ( 4 )
) u_dtack(
    .rst       ( rst                           ),
    .clk       ( clk                           ),
    .cpu_cen   ( cen                           ),
    .cpu_cenb  ( cenb                          ),
    .bus_cs    ( mem_cs                        ),
    .bus_busy  ( obj_wait || !(mem_ok && ok_l) ),
    .bus_legit ( 1'b0                          ),
    .bus_ack   ( 1'b0                          ),
    .BGACKn    ( 1'b1                          ),
    .RnW       ( rnw                           ),
    .ASn       ( asn                           ),
    .DSn       ( dsn                           ),
    .num       ( 3'd1                          ),
    .den       ( 4'd4                          ),
    .waitn     ( 2'd0                          ),
    .DTACKn    ( dtackn                        ),
    .fave      (                               ),
    .fworst    (                               )
);

jtframe_m68k u_cpu(
    .rst      ( rst            ),
    .clk      ( clk            ),
    .cpu_cen  ( cen            ),
    .cpu_cenb ( cenb           ),
    .BERRn    ( 1'b1           ),
    .VPAn     ( !iack          ),
    .BGACKn   ( 1'b1           ),
    .HALTn    ( dip_pause      ),
    .RESETn   (                ),
    .eab      ( addr           ),
    .ASn      ( asn            ),
    .LDSn     ( ldn            ),
    .UDSn     ( udn            ),
    .eRWn     ( rnw            ),
    .DTACKn   ( dtackn || iack ),
    .iEdb     ( din            ),
    .oEdb     ( dout           ),
    .BRn      ( 1'b1           ),
    .BGn      (                ),
    .IPLn     ( ipln           ),
    .FC       ( fc             )
);

endmodule
