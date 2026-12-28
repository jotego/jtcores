/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 19-12-2026 */

module jtargus_objdma(
    input         rst, clk, cen, start,
    input         busak_n,
    output        busrq_n,
    output [12:0] dma_addr,
    output [ 9:0] list_addr,
    output        list_we
);

reg active, primed;
reg [6:0] record;
reg [2:0] slot;

assign busrq_n   = !active;
assign dma_addr  = {2'b10, record, 1'b1, slot};
assign list_addr = {record, slot};
assign list_we   = !rst && active && !busak_n && primed && cen;

always @(posedge clk) begin
    if (rst) begin
        active <= 0;
        primed <= 0;
        record <= 7'h20;
        slot   <= 3;
    end else if (!active) begin
        active <= start && busak_n;
        primed <= 0;
        record <= 7'h20;
        slot   <= 3;
    end else begin
        primed <= !busak_n && !list_we;
        if (list_we) begin
            if (slot == 7) begin
                slot   <= 3;
                record <= record + 7'd1;
                if (&record) active <= 0;
            end else slot <= slot + 3'd1;
        end
    end
end

endmodule
