/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_cache_mux_arb cache_mux_arb_properties u_properties(.*);

module cache_mux_arb_properties(
    input clk, rst, active, ack, dst, dok, rdy, rd, wr,
    input [2:0] active_sel,
    input [7:0] active_onehot, ext_req, ext_rd, ext_wr,
    input [7:0] ext_ack, ext_dst, ext_dok, ext_rdy
);

reg past_valid = 0;

wire [7:0] f_sel = active ? 8'b1 << active_sel : 0;

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) if (past_valid) begin
    assert(active_onehot == f_sel);
    assert(ext_ack == (ack ? f_sel : 0));
    assert(ext_dst == (dst ? f_sel : 0));
    assert(ext_dok == (dok ? f_sel : 0));
    assert(ext_rdy == (rdy ? f_sel : 0));
    assert(rd == (active && ext_rd[active_sel]));
    assert(wr == (active && ext_wr[active_sel]));
    if ($past(rst)) assert(!active);
    else if ($past(active)) begin
        assert(active == !$past(rdy));
        if (active) assert($stable(active_sel));
    end else assert(f_sel == ($past(ext_req) & -$past(ext_req)));
    cover(active && active_sel == 7 && ext_req[0] && rdy);
    cover(active && $past(&ext_req && !active && !rst));
end

endmodule
