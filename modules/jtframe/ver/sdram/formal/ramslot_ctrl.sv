/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_ramslot_ctrl ramslot_ctrl_properties #(
    .SW(SW),
    .WRSW(WRSW),
    .DW0(DW0),
    .DW1(DW1),
    .SDRAMW(SDRAMW)
) u_properties(.*);

module ramslot_ctrl_properties #(
    parameter SW, WRSW, DW0, DW1, SDRAMW
)(
    input clk, rst, data_rdy, sdram_ack, sdram_rd, sdram_wr, erase_bsy,
    input [SW-1:0] req, slot_sel,
    input [SW*SDRAMW-1:0] slot_addr_req,
    input [WRSW-1:0] req_rnw,
    input [DW0+DW1-1:0] slot_din,
    input [2*WRSW-1:0] wrmask,
    input [SDRAMW-1:0] sdram_addr,
    input [15:0] data_write,
    input [1:0] sdram_wrmask
);

reg past_valid = 0;

wire [SW-1:0] f_candidates = req & ~slot_sel;
wire [SW-1:0] f_next = f_candidates & -f_candidates;
wire f_select = !slot_sel || data_rdy;

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) if (past_valid) begin
    assert($onehot0(slot_sel));
    assert(!(sdram_rd && sdram_wr));
    if ($past(rst)) assert(!slot_sel && !sdram_rd && !sdram_wr);
    else begin
        assert(slot_sel == $past(f_select ? f_next : slot_sel));
        if (!$past(f_select)) begin
            assert($stable({sdram_addr,data_write,sdram_wrmask}));
            assert(sdram_rd == $past(sdram_rd && !sdram_ack));
            assert(sdram_wr == $past(sdram_wr && !sdram_ack));
        end
        cover($past(slot_sel && data_rdy && sdram_ack) && sdram_wr);
        cover(slot_sel[SW-1] && sdram_rd);
    end
end

for (genvar n=0; n<SW; n=n+1) begin : f_port
    wire [SDRAMW-1:0] address = slot_addr_req[n*SDRAMW+:SDRAMW];
    always @(posedge clk) if (past_valid && $past(!rst && f_select && f_next[n])) begin
        if (n >= WRSW) begin
            assert(sdram_rd && !sdram_wr);
            assert(sdram_addr == $past(address));
        end else begin
            assert(sdram_rd == $past(req_rnw[n]) && sdram_wr != sdram_rd);
            if (DW0 == 8) begin
                assert(sdram_addr == ($past(address) >> 1));
                assert(sdram_wrmask == ($past(address[0]) ? 2'b01 : 2'b10));
                assert(data_write == ($past(erase_bsy) ? 0 : {2{$past(slot_din[7:0])}}));
            end else begin
                assert(sdram_addr == $past(address));
                assert(sdram_wrmask == ($past(erase_bsy) ? 0 : $past(wrmask[n*2+:2])));
                assert(data_write == ($past(erase_bsy) ? 0 : $past(slot_din[n*DW0+:DW0])));
            end
        end
    end
end

endmodule
