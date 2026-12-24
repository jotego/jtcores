/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 21-12-2026 */

module jtargus_priority(
    input            rst, clk, pxl_cen,
    input      [7:0] map_addr, tile_addr, text_addr,
    input            cpu_cs, tile_valid,
    input      [9:0] cpu_addr,
    output           pal_valid,
    output     [9:0] pal_addr
);

reg [9:0] video_addr;
reg       video_valid;
wire      opaque = text_addr[3:0] != 4'hf;

assign pal_valid = cpu_cs | video_valid;
assign pal_addr  = cpu_cs ? cpu_addr : video_addr;

always @(posedge clk) begin
    if (rst) begin
        video_addr  <= 0;
        video_valid <= 0;
    end else if (pxl_cen) begin
        video_valid <= opaque | tile_valid;
        if      (opaque)                               video_addr <= {2'b11, text_addr};
        else if (tile_valid && tile_addr[3:0] != 4'hf) video_addr <= {2'b01, tile_addr};
        else                                           video_addr <= {2'b00, map_addr};
    end
end

endmodule
