/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 22-11-2020 */

// Generic FIR filter for stereo signals
// out[n] = sum_{k=0}^{KMAX-1} c[k]*in[n-k], with Q15 coefficients
// Max 127 coefficients. It takes KMAX+4 clock cycles per sample

// Parameters
// KMAX = number of coefficients (8 bit value)
// COEFFS = hex file with filter coefficients, zero padded to KMAX

module jtframe_fir(
    input             rst,
    input             clk,
    input             sample,
    input      signed [15:0] l_in,
    input      signed [15:0] r_in,
    output reg signed [15:0] l_out,
    output reg signed [15:0] r_out
);

parameter [7:0] KMAX = 8'd127;
parameter COEFFS = "filter.hex";

localparam WA=40;

reg signed [15:0] coeff[0:511];
reg        [31:0] hist[0:127];
reg        [ 6:0] pt_wr, pt_rd;
reg        [ 7:0] cnt;
reg               busy, rd_ok, mul_ok;
reg signed [15:0] c, xl, xr;
reg signed [31:0] p_l, p_r;
reg signed [WA-1:0] acc_l, acc_r;
wire       [ 8:0] coeff_addr = {2'd0, cnt[6:0]};

function signed [15:0] sat;
    input signed [WA-1:0] a;
    sat = a[WA-1:30]=={(WA-30){a[30]}} ? a[30:15] : {a[WA-1], {15{~a[WA-1]}}};
endfunction

always @(posedge clk) begin
    c          <= coeff[coeff_addr];
    {xl, xr}   <= hist[pt_rd];
    if( sample ) hist[pt_wr] <= {l_in, r_in};
end

always @(posedge clk) begin
    if( rst ) begin
        l_out  <= 0;
        r_out  <= 0;
        pt_rd  <= 0;
        pt_wr  <= 0;
        cnt    <= 0;
        busy   <= 0;
        rd_ok  <= 0;
        mul_ok <= 0;
        p_l    <= 0;
        p_r    <= 0;
        acc_l  <= 0;
        acc_r  <= 0;
    end else if( sample ) begin
        pt_rd  <= pt_wr;
        pt_wr  <= pt_wr+7'd1;
        cnt    <= 0;
        busy   <= 1;
        rd_ok  <= 0;
        mul_ok <= 0;
        acc_l  <= 0;
        acc_r  <= 0;
    end else if( busy ) begin
        rd_ok  <= cnt < KMAX;
        if( cnt < KMAX ) begin
            cnt   <= cnt+8'd1;
            pt_rd <= pt_rd-7'd1;
        end
        mul_ok <= rd_ok;
        if( rd_ok ) begin
            p_l <= xl*c;
            p_r <= xr*c;
        end
        if( mul_ok ) begin
            acc_l <= acc_l + {{(WA-32){p_l[31]}}, p_l};
            acc_r <= acc_r + {{(WA-32){p_r[31]}}, p_r};
        end
        if( cnt==KMAX && !rd_ok && !mul_ok ) begin
            l_out <= sat(acc_l);
            r_out <= sat(acc_r);
            busy  <= 0;
        end
    end
end

integer i;
initial begin
    for( i=0; i<128; i=i+1 ) hist[i] = 0;
    $readmemh( COEFFS, coeff );
end
endmodule
