/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

bind jtframe_romrq_bcache romrq_bcache_properties #(
    .AW(AW),
    .DW(DW),
    .SDRAMW(SDRAMW)
) u_properties(.*);

module romrq_bcache_properties #(
    parameter AW, DW, SDRAMW
)(
    input clk, rst, addr_ok, req, data_ok, hit0, hit1, clr, we, dend,
    input [AW-1:0] addr, cached_addr0, cached_addr1,
    input [SDRAMW-1:0] sdram_addr, offset,
    input [31:0] cached_data0, cached_data1,
    input [15:0] din,
    input [DW-1:0] dout,
    input [1:0] good
);

reg past_valid = 0;

wire [AW-1:0] f_line = addr & (DW == 8 ? ~AW'(3) : ~AW'(1));
wire [31:0] f_data = hit0 ? cached_data0 : cached_data1;
wire [1:0] f_byte = DW == 8 ? addr[1:0] : DW == 16 ? {addr[0],1'b0} : 2'd0;

always @(posedge clk) begin
    if (!past_valid) assume(rst);
    past_valid <= 1;
end

always @(posedge clk) if (past_valid) begin
    assert(sdram_addr == offset + (f_line >> (DW == 8)));
    assert(req == (addr_ok && !we && !(good[0] && cached_addr0 == f_line)
                                   && !(good[1] && cached_addr1 == f_line)));
    if (data_ok) begin
        assert(!req && (hit0 || hit1));
        assert(dout == DW'(f_data >> (8*f_byte)));
    end
    if ($past(rst || (clr && !we))) assert(!good && !data_ok);
    if ($past(!rst && we && dend)) assert(cached_data0 == {$past(din),$past(cached_data0[31:16])});
    cover(data_ok && hit0);
    cover(data_ok && !hit0 && hit1);
end

endmodule
