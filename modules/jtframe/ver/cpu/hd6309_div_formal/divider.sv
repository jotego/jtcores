/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_hd6309_arith divider_properties u_properties(.*);

module divider_properties(
    input clk, rst, busy, done, start, divide_by_zero, range_overflow,
    input [1:0] op,
    input [31:0] lhs, result, dividend_shift,
    input [15:0] rhs, divisor_magnitude, quotient_work,
    input [16:0] remainder_work,
    input [7:0] cc_flags,
    input [4:0] steps_remaining,
    input divd_mode, lhs_negative, quotient_negative
);

reg past_valid = 0;

wire signed [31:0] f_x;
wire signed [15:0] f_y;
wire [31:0] f_a;
wire [15:0] f_b, f_hi;
wire [31:0] f_tail;
wire        f_small, f_accept;
wire [15:0] f_q, f_r;
wire        f_v, f_n;
wire [41:0] f_outputs;

assign f_small  = op == 1;
assign f_accept = !busy && start && (f_small || op == 2);
assign f_x      = f_small ? {{16{lhs[15]}},lhs[15:0]} : lhs;
assign f_y      = f_small ? {{8{rhs[7]}},rhs[7:0]} : rhs;
assign f_a      = f_x < 0 ? -f_x : f_x;
assign f_b      = f_y < 0 ? -f_y : f_y;
assign f_hi     = f_small ? {8'd0,f_a[15:8]} : f_a[31:16];
assign f_tail   = f_small ? f_a << 24 : f_a << 16;
assign f_outputs = {result,cc_flags,divide_by_zero,range_overflow};

assign f_v = divd_mode ? quotient_work[7] : quotient_work[15];
assign f_q = quotient_negative && !f_v ? -quotient_work : quotient_work;
assign f_r = lhs_negative ? -remainder_work[15:0] : remainder_work[15:0];
assign f_n = f_v ? divd_mode : (divd_mode ? f_q[7] : f_q[15]);

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) begin
    if (past_valid) begin
        assert(!(busy && done));
        if (busy) begin
            assert(!divide_by_zero && !range_overflow);
            assert(remainder_work < divisor_magnitude);
            assert(steps_remaining >= 1);
            assert(steps_remaining <= (divd_mode ? 8 : 16));
            assert(({16'd0,quotient_work} << steps_remaining) <
                   (divd_mode ? 32'd256 : 32'd65536));
            if (divd_mode) assert(divisor_magnitude <= 128);
        end

        if ($past(rst)) begin
            assert(!busy && !done && f_outputs == 0);
        end else if ($past(busy)) begin
            assert(steps_remaining == $past(steps_remaining) - 1);
            assert(done == (steps_remaining == 0));
            assert(busy == !done);
            assert(!divide_by_zero && !range_overflow);
            assert($stable({divd_mode,divisor_magnitude,lhs_negative,quotient_negative}));
            assert(dividend_shift == ($past(dividend_shift) << 1));
            assert(quotient_work[15:1] == $past(quotient_work[14:0]));
            assert({$past(remainder_work),$past(dividend_shift[31])} ==
                   {1'b0,remainder_work} +
                   (quotient_work[0] ? {2'b0,divisor_magnitude} : 18'd0));
            assert(remainder_work < divisor_magnitude);
            if (done) begin
                assert(result == (divd_mode ? {16'd0,f_r[7:0],f_q[7:0]} : {f_r,f_q}));
                assert(cc_flags == {4'd0,f_n,quotient_work == 0,f_v,f_q[0]});
                cover(divd_mode && !f_v);
                cover(divd_mode && f_v);
                cover(!divd_mode && !f_v);
                cover(!divd_mode && f_v);
            end
        end else if ($past(f_accept)) begin
            assert(divide_by_zero == ($past(f_b) == 0));
            assert(range_overflow == ($past(f_b) != 0 && $past(f_hi) >= $past(f_b)));
            assert(done == (divide_by_zero || range_overflow));
            assert(busy == !done);
            if (divide_by_zero) begin
                assert(result == 0 && cc_flags == 0);
                cover($past(f_small));
                cover(!$past(f_small));
            end else if (range_overflow) begin
                assert(result == $past(f_a));
                assert(cc_flags == {4'd0,$past(f_x[31]),3'b010});
                cover($past(f_small));
                cover(!$past(f_small));
            end else begin
                assert(divd_mode == $past(f_small));
                assert(steps_remaining == (divd_mode ? 8 : 16));
                assert(quotient_work == 0 && remainder_work == $past(f_hi));
                assert(dividend_shift == $past(f_tail));
                assert(divisor_magnitude == $past(f_b));
                assert(lhs_negative == $past(f_x[31]));
                assert(quotient_negative == $past(f_x[31] ^ f_y[15]));
            end
        end else if (!$past(start)) begin
            assert(!busy && $stable({done,f_outputs}));
        end
    end
end

endmodule
