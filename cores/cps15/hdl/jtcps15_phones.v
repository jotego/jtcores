/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-12-2026 */

module jtcps15_phones(
    input                clk,
    input                rst,
    input                enable,
    input  signed [15:0] lin, rin,
    output signed [15:0] lout, rout
);

reg [31:0] coeff[0:63], history[0:63];
reg [31:0] pair, taps;
reg [10:0] cnt;
reg [ 5:0] head;
reg [ 6:0] filled;
reg [ 1:0] phase;
reg valid;
reg signed [15:0] sample, weight, left, right;
reg signed [31:0] product;
reg signed [35:0] acc_l, acc_r;
wire [5:0] index;
wire signed [35:0] term;

function signed [15:0] clip(input signed [35:0] v);
    clip = v > 36'sd1073741823 ? 16'sh7fff :
           v < -36'sd1073741824 ? 16'sh8000 : v[30:15];
endfunction

initial $readmemh("jtcps15_phones.hex",coeff);

assign index = cnt[7:2];
assign term  = {{4{product[31]}},product};
assign lout  = enable ? left  : lin;
assign rout  = enable ? right : rin;

always @(posedge clk) begin
    if( cnt==11'd1999 ) history[head] <= {lin,rin};
    pair <= history[head-6'd1-index];
    taps <= coeff[index];
end

always @(posedge clk) begin
    if( rst ) begin
        cnt     <= 11'd1999;
        head    <= 0;
        filled  <= 0;
        phase   <= 0;
        valid   <= 0;
        sample  <= 0;
        weight  <= 0;
        product <= 0;
        acc_l   <= 0;
        acc_r   <= 0;
        left    <= 0;
        right   <= 0;
    end else begin
        cnt <= cnt+11'd1;
        if( cnt==11'd1999 ) begin
            cnt  <= 0;
            head <= head+6'd1;
            if( filled!=64 ) filled <= filled+7'd1;
        end
        phase  <= cnt[1:0];
        valid  <= {1'b0,index} < filled;
        sample <= !valid ? 16'd0 : phase[0] ? pair[15:0] : pair[31:16];
        weight <= ^phase ? taps[15:0] : taps[31:16];
        product <= sample * weight;
        if( cnt==2 ) begin
            acc_l <= 36'sd16384;
            acc_r <= 36'sd16384;
        end
        if( cnt>=3 && cnt<259 ) begin
            if( cnt[1:0]==3 || cnt[1:0]==0 )
                acc_l <= acc_l + term;
            else
                acc_r <= acc_r + term;
        end
        if( cnt==259 ) begin
            left  <= clip(acc_l);
            right <= clip(acc_r);
        end
    end
end

endmodule
