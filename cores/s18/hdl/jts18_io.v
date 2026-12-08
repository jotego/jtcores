/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-4-2024 */

// 315-5296 IO controller
// Based on MAME's implementation and PCB schematics

module jts18_io(
    input             rst,
    input             clk,
    input             cen,
    input       [5:0] addr,
    input       [7:0] din,
    output reg  [7:0] dout,
    input             we,
    // eight 8-bit ports
    input       [7:0] pa_i, pb_i, pc_i, pd_i,
                      pe_i, pf_i, pg_i, ph_i,
    output      [7:0] pa_o, pb_o, pc_o, pd_o,
                      pe_o, pf_o, pg_o, ph_o,
    // three output pins
    output            aux0,
    output            aux1,
    output            aux2,
    output reg        ckot,
    input       [7:0] debug_bus,
    output reg  [7:0] st_dout
);

reg [7:0] pout[0:7];
reg [7:0] dir;
reg [7:0] cnt;
reg [3:0] ckdiv;
reg [3:0] ckmask;

assign pa_o = dir[0] ? pout[0] : pa_i;
assign pb_o = dir[1] ? pout[1] : pb_i;
assign pc_o = dir[2] ? pout[2] : pc_i;
assign pd_o = dir[3] ? pout[3] : pd_i;
assign pe_o = dir[4] ? pout[4] : pe_i;
assign pf_o = dir[5] ? pout[5] : pf_i;
assign pg_o = dir[6] ? pout[6] : pg_i;
assign ph_o = dir[7] ? pout[7] : ph_i;

assign aux0 = cnt[0];
assign aux1 = cnt[1];
assign aux2 = cnt[3] ? 1'b0 : cnt[2]; // should output a clock when cnt[3] is high
    // d4,5: CNT2 clock divider (0= CLK/4, 1= CLK/8, 2= CLK/16, 3= CLK/2)
    // d6,7: CKOT clock divider (0= CLK/4, 1= CLK/8, 2= CLK/16, 3= CLK/2)
    // TODO..

always @* begin
    case( cnt[7:6] )
        2'd0: ckmask = 4'b0011;
        2'd1: ckmask = 4'b0111;
        2'd2: ckmask = 4'b1111;
        2'd3: ckmask = 4'b0001;
    endcase
end

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        ckdiv <= 0;
        ckot  <= 0;
    end else begin
        ckot <= cen && (ckdiv & ckmask)==ckmask;
        if( cen ) ckdiv <= ckdiv + 1'd1;
    end
end

always @(posedge clk) begin
    casez(debug_bus[3:0])
        4'b0???: st_dout <= pout[debug_bus[2:0]];
        4'b1??0: st_dout <= dir;
        4'b1??1: st_dout <= cnt;
    endcase
end

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        pout[0] <= 0; pout[1] <= 0; pout[2] <= 0; pout[3] <= 0;
        pout[4] <= 0; pout[5] <= 0; pout[6] <= 0; pout[7] <= 0;
        dir     <= 0; // ports set as input
        cnt     <= 0;
    end else begin
        case(addr)
            0: dout <= pa_o;
            1: dout <= pb_o;
            2: dout <= pc_o;
            3: dout <= pd_o;
            4: dout <= pe_o;
            5: dout <= pf_o;
            6: dout <= pg_o;
            7: dout <= ph_o;
            8: dout <= "S";
            9: dout <= "E";
           10: dout <= "G";
           11: dout <= "A";
           6'hc,6'he: dout <= cnt;
           6'hd,6'hf: dout <= dir;
           default: dout <= 8'hff;
        endcase
        if( we ) casez(addr)
            6'b00_0???: pout[addr[2:0]] <= din;
            6'h0e: cnt <= din;
            6'h0f: dir <= din;
            default:;
        endcase
    end
end

endmodule