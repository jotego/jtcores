/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_dwnld dwnld_properties #(
    .SDRAMW(SDRAMW)
) u_properties(.*);

module dwnld_properties #(
    parameter SDRAMW
)(
    input clk, use_ioctl_wr, use_ioctl_rom, use_header, sdram_ack,
    input prog_we, prog_rd, prom_we, pend_we,
    input [SDRAMW-1:1] nx_prog_addr, prog_addr, pend_addr,
    input [7:0] use_ioctl_dout, data_out, pend_data,
    input [15:0] prog_data,
    input [1:0] nx_prog_mask, nx_prog_ba, prog_mask, prog_ba, pend_mask, pend_ba
);

reg past_valid = 0;

wire f_push = use_ioctl_wr && use_ioctl_rom && !use_header;
wire f_pop = prog_we && sdram_ack;
wire [1:0] f_count = {1'b0,prog_we} + pend_we;
localparam FW = SDRAMW-1 + 8 + 2 + 2;
wire [FW-1:0] f_input = {nx_prog_addr,use_ioctl_dout,nx_prog_mask,nx_prog_ba};
wire [FW-1:0] f_head = {prog_addr,data_out,prog_mask,prog_ba};
wire [FW-1:0] f_tail = {pend_addr,pend_data,pend_mask,pend_ba};

always @(posedge clk) begin
    past_valid <= 1;
end

always @(posedge clk) begin
    assume(!(f_push && pend_we && !f_pop));
    assert(!pend_we || prog_we);
    assert(!prom_we && !prog_rd);
    assert(prog_data == {2{data_out}});
    if (past_valid) begin
        assert(f_count == $past(f_count + f_push - f_pop));
        if ($past(prog_we && !f_pop)) assert($stable(f_head));
        if ($past(f_pop && pend_we)) assert(f_head == $past(f_tail));
        if ($past(f_push)) begin
            if (pend_we) assert(f_tail == $past(f_input));
            else assert(f_head == $past(f_input));
        end
        if ($past(pend_we && !f_pop)) assert($stable(f_tail));
        cover(f_push && f_pop && pend_we);
        cover(!prog_we && $past(f_pop));
    end
end

endmodule
