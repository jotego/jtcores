/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_cache_ctrl cache_ctrl_properties #(
    .EW(EW),
    .SETW(SETW),
    .WAYW(WAYW),
    .LAST_SET(LAST_SET),
    .LAST_WAY(LAST_WAY)
) u_properties(.*);

module cache_ctrl_properties #(
    parameter EW, SETW, WAYW, LAST_SET, LAST_WAY
)(
    input clk, rst, flushing, invalidating, flush_done, invalidate_done, ok,
    input ext_rd, ext_wr, ext_ack, ext_rdy, tag_update_en, tag_clear_en,
    input tag_update_valid_n, tag_update_dirty_n, hit_now, victim_dirty_now,
    input scan_valid_now, scan_dirty_now,
    input [15:0] req_we, stream_we,
    input [EW-1:1] ext_addr,
    input [SETW-1:0] clr_set, flush_set_l,
    input [WAYW-1:0] flush_way_l,
    input [4:0] st, S_FLUSH_WAIT, S_FLUSH_CHECK, S_FLUSH_ADVANCE, S_WB_LOAD,
    input [4:0] S_WB_PRIME, S_WB_REQ, S_WB_STREAM, S_WB_GAP, S_WR_COMMIT,
    input [4:0] S_INVAL_CLEAR, S_LOOKUP, S_FILL_REQ
);

reg past_valid = 0;

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) if (past_valid) begin
    assert(!(ext_rd && ext_wr));
    if (flushing) assert(st == S_FLUSH_WAIT || st == S_FLUSH_CHECK ||
        st == S_FLUSH_ADVANCE || st == S_WB_LOAD || st == S_WB_PRIME ||
        st == S_WB_REQ || st == S_WB_STREAM || st == S_WB_GAP);
    assert(!(flushing && invalidating));
    assert(!(tag_update_en && tag_clear_en));
    assert(!(req_we && stream_we));
    if (tag_update_en) begin
        assert(tag_update_valid_n);
        assert(tag_update_dirty_n == (st == S_WR_COMMIT));
    end
    if (invalidating) assert(st == S_INVAL_CLEAR && tag_clear_en);
    if ($past(rst)) assert(!flush_done && !invalidate_done && !ok);
    else begin
        assert(invalidate_done == $past(st == S_INVAL_CLEAR && clr_set == LAST_SET));
        assert(flush_done == $past(st == S_FLUSH_ADVANCE &&
                                   flush_set_l == LAST_SET && flush_way_l == LAST_WAY));
        if ($past(st == S_LOOKUP && !hit_now))
            assert(st == ($past(victim_dirty_now) ? S_WB_LOAD : S_FILL_REQ));
        if ($past(st == S_FLUSH_CHECK && scan_valid_now && scan_dirty_now))
            assert(st == S_WB_LOAD);
        if ($past(st == S_WB_STREAM && !ext_rdy)) assert(st == S_WB_STREAM);
        if ($past(st == S_WB_REQ && !ext_ack)) assert(ext_wr && $stable(ext_addr));
        if ($past(st == S_FILL_REQ && !ext_ack)) assert(ext_rd && $stable(ext_addr));
        cover(flush_done);
        cover(invalidate_done);
        cover(st == S_WB_GAP && !flushing);
        cover(tag_update_en && tag_update_dirty_n);
    end
end

endmodule
