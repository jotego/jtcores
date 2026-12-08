/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 28-11-2026 */

// SN7497 synchronous 6-bit binary rate multiplier (TI SDLS130 logic diagram)
// Synchronous model: each cen is one period of the chip's clock input.
// During a period the counter holds its value c and the outputs show the
// pulse of that period. The counter advances at the end of the period
// (rising edge of the chip clock), when enable_in is low.
//
// Rate gate for input B(5-j) is active when the j lowest counter bits are
// one and bit j is zero (c[0]=0 selects B5, c[1:0]=01 selects B4, ...,
// c[5:0]=011111 selects B0). c=63 produces no pulse. In 64 periods the chip
// gives exactly rate pulses.
//
//   z_n    low on a pulse period (pin 5). Stays high for rate 0
//   y      ~(z_n & unity), pin 6. unity/cascade is pin 12
//   en_o_n low when the counter is 63 and enable_in is low (pin 7)
// clr is CLEAR (pin 13, active high), applied synchronously here.
// strb_n is STROBE (pin 10): high inhibits the rate gates, not the counter.
// Documentation and FPGA resources: $JTFRAME/ver/jt7497/README.md

module jt7497(
    input            rst,
    input            clk,
    input            cen,
    input            clr,
    input            en_n,
    input            strb_n,
    input            unity,
    input      [5:0] rate,
    output reg       z_n,
    output           y,
    output           en_o_n,
    output reg [5:0] cnt
);

reg [5:0] sel;

assign y      = ~(z_n & unity);
assign en_o_n = ~(&cnt & ~en_n);

always @* begin
    sel[5] = ~cnt[0];
    sel[4] = cnt[0]   == 1'b1     && ~cnt[1];
    sel[3] = cnt[1:0] == 2'b11    && ~cnt[2];
    sel[2] = cnt[2:0] == 3'b111   && ~cnt[3];
    sel[1] = cnt[3:0] == 4'b1111  && ~cnt[4];
    sel[0] = cnt[4:0] == 5'b11111 && ~cnt[5];
    z_n    = strb_n || (sel & rate)==0;
end

always @(posedge clk) begin
    if( rst || clr ) begin
        cnt <= 0;
    end else if( cen && !en_n ) begin
        cnt <= cnt + 6'd1;
    end
end

endmodule
