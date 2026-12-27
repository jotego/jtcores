/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_sdram64_rfsh sdram64_rfsh_properties #(
    .CW(CW),
    .STW(STW),
    .RFRSH(RFRSH),
    .RFSHCNT(RFSHCNT)
) u_properties(.*);

module sdram64_rfsh_properties #(
    parameter CW, STW, RFRSH, RFSHCNT
)(
    input clk, rst, start, last_start, help, bg, br, rfshing,
    input [STW-1:0] st,
    input [CW-1:0] cnt,
    input [CW:0] next_cnt,
    input [3:0] cmd, CMD_PRECHARGE, CMD_REFRESH, CMD_NOP
);

reg past_valid = 0;

wire f_add = start && !last_start;
wire f_sub = st[STW-1] && cnt != 0;
wire f_collision = f_add && f_sub && !help && !next_cnt[CW];

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) begin
    assume(!bg || (br && !rfshing));
    if (past_valid) begin
        assert($onehot(st));
        if (!rfshing) assert(st == 1);
        if ($past(rst)) assert(!last_start && !cnt && !br && !rfshing && !help);
        else begin
            assert(last_start == $past(start));
            if (!$past(f_add)) assert(cnt == $past(cnt - f_sub));
            if ($past(f_add && !f_sub && !help && !next_cnt[CW]))
                assert(cnt == $past(cnt + CW'(RFSHCNT)));
            if ($past(f_add && (help || next_cnt[CW])))
                assert(cnt == ({CW{1'b1}} - $past(f_sub)));
            if ($past(bg)) assert(rfshing);
            assert(cmd == ($past(st[0]) ? CMD_PRECHARGE :
                           $past(st[RFRSH]) ? CMD_REFRESH : CMD_NOP));
            cover(rfshing && cmd == CMD_REFRESH);
            cover(help && br);
            cover(f_collision && rfshing);
            if ($past(f_collision)) assert(cnt == $past(cnt + CW'(RFSHCNT) - 1));
        end
    end
end

endmodule
