/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_cache_mux_flush cache_mux_flush_properties #(
    .INVAL_MASK0(INVAL_MASK0),
    .INVAL_MASK1(INVAL_MASK1),
    .INVAL_MASK2(INVAL_MASK2),
    .INVAL_MASK3(INVAL_MASK3)
) u_properties(.*);

module cache_mux_flush_properties #(
    parameter INVAL_MASK0, INVAL_MASK1, INVAL_MASK2, INVAL_MASK3
)(
    input clk, rst, inval_active,
    input [3:0] cache_flush_done, flush_done_out, flush_inval_active,
    input [3:0] flush_inval_pending, delayed_flush_done,
    input [7:0] cache_invalidate, cache_invalidate_done, inval_mask_l, inval_done_seen
);

reg past_valid = 0;

localparam [3:0] MASKED = {|INVAL_MASK3, |INVAL_MASK2, |INVAL_MASK1, |INVAL_MASK0};
wire [3:0] f_queue = flush_inval_pending | (cache_flush_done & MASKED);
wire [3:0] f_launch = inval_active ? 4'd0 : f_queue & -f_queue;
wire [7:0] f_mask = (f_launch[0] ? INVAL_MASK0 : 8'd0) |
                    (f_launch[1] ? INVAL_MASK1 : 8'd0) |
                    (f_launch[2] ? INVAL_MASK2 : 8'd0) |
                    (f_launch[3] ? INVAL_MASK3 : 8'd0);
wire [7:0] f_waiting = ~inval_done_seen;
wire f_last = inval_active && !(|(f_waiting & ~cache_invalidate_done));

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) if (past_valid) begin
    assert((flush_done_out & ~MASKED) == (cache_flush_done & ~MASKED));
    assert(((flush_inval_pending | flush_inval_active) & ~MASKED) == 0);
    assert($onehot0(flush_inval_active));
    assert(inval_active == (|f_waiting));
    assert((f_waiting & ~inval_mask_l) == 0);
    if ($past(rst)) begin
        assert(!inval_active && !flush_inval_pending && !cache_invalidate);
        assert(!delayed_flush_done);
    end else begin
        assert(flush_inval_pending == $past(f_queue ^ f_launch));
        assert(cache_invalidate == $past(f_mask));
        assert(delayed_flush_done == ($past(f_last) ? $past(flush_inval_active) : 0));
        assert((flush_done_out & MASKED) == delayed_flush_done);
        if ($past(inval_active)) begin
            assert(f_waiting == $past(f_waiting & ~cache_invalidate_done));
            if (inval_active) assert($stable(flush_inval_active));
        end else begin
            assert(flush_inval_active == $past(f_launch));
            assert(f_waiting == $past(f_mask));
        end
        cover(delayed_flush_done[1] && flush_inval_pending[0]);
        cover(inval_active && f_waiting != inval_mask_l && f_last);
    end
end

endmodule
