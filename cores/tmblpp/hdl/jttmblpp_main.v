/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jttmblpp_main(
    input             rst,
    input             clk,
    input             LVBL,
    input             dip_pause,
    input      [ 1:0] board,
    input      [ 5:0] joystick1, joystick2,
    input      [ 1:0] start, coin,
    input             service,
    input      [15:0] dips,
    output     [23:1] addr,
    output     [15:0] dout,
    output     [ 1:0] we,
    output            rom_cs, work_cs, sprite_cs, pal_cs,
    output            ctl_cs, pf1_cs, pf2_cs, rs1_cs, rs2_cs,
    output            snd_we, obj_copy,
    input             obj_busy,
    input      [15:0] rom_data, work_data, sprite_data, pal_data,
    input      [15:0] ctl_data, pf1_data, pf2_data, rs1_data, rs2_data,
    input             rom_ok, work_ok
);

wire ASn, UDSn, LDSn, RnW, DTACKn, cen, cenb;
wire [2:0] FC;
wire iack = &FC && !ASn;
wire access = !ASn && !iack && !(UDSn && LDSn);
wire read_cycle = access && RnW;
wire write_cycle = access && !RnW;
wire tumble = board == 2'd0;
wire burger = board == 2'd1;
wire [7:0] work_page = tumble ? 8'h12 : burger ? 8'h10 : 8'h1a;
wire [7:0] sprite_page = tumble ? 8'h1a : 8'h12;
wire [7:0] latch_page = burger ? 8'h1a : 8'h10;
wire cabinet_cs = addr == 23'h0c0000;
wire dips_cs = addr == 23'h0c0001;
wire system_cs = addr == 23'h0c0004;
wire ack_cs = addr == 23'h0c0005;
wire obj_dma_cs = addr == 23'h0c0006;
wire sprite_wait = sprite_cs && write_cycle && obj_busy;
`ifdef TMBLPP_WORK_SDRAM
wire mem_cs = rom_cs || work_cs || sprite_wait;
wire mem_ok = !sprite_wait && (work_cs ? work_ok : rom_ok);
`else
wire mem_cs = rom_cs || sprite_wait;
wire mem_ok = !sprite_wait && rom_ok;
`endif

reg write_l, ok_l;
wire irq;
reg [15:0] din;

assign rom_cs    = read_cycle && addr[23:19] == 0 && (tumble || !addr[18]);
assign work_cs   = access && addr[23:14] == {work_page, 2'b00};
assign sprite_cs = access && addr[23:11] == {sprite_page, 5'b0};
assign pal_cs    = access && addr[23:11] == 13'h0280;
assign ctl_cs    = access && addr[23:4] == 20'h30000 && (!tumble || write_cycle);
assign pf1_cs    = access && addr[23:13] == 11'h190 && (!tumble || !addr[12]);
assign pf2_cs    = access && addr[23:13] == 11'h191 && (!tumble || !addr[12]);
assign rs1_cs    = access && addr[23:11] == 13'h0680 && (!tumble || write_cycle);
assign rs2_cs    = access && addr[23:11] == 13'h0684 && (!tumble || write_cycle);
assign we = {2{write_cycle && !sprite_wait}} & ~{UDSn, LDSn};
assign snd_we = write_cycle && !write_l && !LDSn && addr == {latch_page, 15'b0};
assign obj_copy = write_cycle && !LDSn && obj_dma_cs && dout[0];

always @(posedge clk) begin
    if (rst) begin
        write_l <= 0;
        ok_l    <= 0;
    end else begin
        write_l <= write_cycle;
        ok_l    <= mem_ok;
    end
end

always @(posedge clk) begin
    case (1'b1)
        rom_cs:    din <= rom_data;
        work_cs:   din <= work_data;
        sprite_cs: din <= sprite_data;
        pal_cs:    din <= pal_data;
        ctl_cs:    din <= ctl_data;
        pf1_cs:    din <= pf1_data;
        pf2_cs:    din <= pf2_data;
        rs1_cs:    din <= rs1_data;
        rs2_cs:    din <= rs2_data;
        cabinet_cs:din <= {start[1], 1'b1, joystick2, start[0], 1'b1, joystick1};
        dips_cs:   din <= dips;
        system_cs: din <= {12'hfff, ~LVBL, service, coin};
        obj_dma_cs:din <= 16'd0;
        default:   din <= 16'hffff;
    endcase
end

jtframe_ff #(
    .EDGE_RESET ( 1'b1 )
) u_vblank_irq(
    .clk     ( clk                  ),
    .rst     ( rst                  ),
    .cen     ( 1'b1                 ),
    .din     ( 1'b1                 ),
    .q       ( irq                  ),
    .qn      (                      ),
    .set     ( 1'b0                 ),
    .clr     ( read_cycle && ack_cs ),
    .sigedge ( ~LVBL                )
);

jtframe_68kdtack_cen #(
    .W ( 10 )
) u_dtack(
    .rst       ( rst               ),
    .clk       ( clk               ),
    .cpu_cen   ( cen               ),
    .cpu_cenb  ( cenb              ),
    .bus_cs    ( mem_cs            ),
    .bus_busy  ( !(mem_ok && ok_l) ),
    .bus_legit ( 1'b0              ),
    .bus_ack   ( 1'b0              ),
    .BGACKn    ( 1'b1              ),
    .RnW       ( RnW               ),
    .ASn       ( ASn               ),
    .DSn       ( {UDSn, LDSn}      ),
    .num       ( 9'd135            ),
    .den       ( 10'd704           ),
    .waitn     ( 2'd0              ),
    .DTACKn    ( DTACKn            ),
    .fave      (                   ),
    .fworst    (                   )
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
    .ASn      ( ASn                   ),
    .LDSn     ( LDSn                  ),
    .UDSn     ( UDSn                  ),
    .eRWn     ( RnW                   ),
    .DTACKn   ( DTACKn || iack        ),
    .iEdb     ( din                   ),
    .oEdb     ( dout                  ),
    .BRn      ( 1'b1                  ),
    .BGn      (                       ),
    .IPLn     ( irq ? 3'b001 : 3'b111 ),
    .FC       ( FC                    )
);

endmodule
