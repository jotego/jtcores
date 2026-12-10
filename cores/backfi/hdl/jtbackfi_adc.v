/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 10-12-2026 */

module jtbackfi_adc(
    input            rst, clk, cen, start, channel, paddle_mode,
    input      [7:0] axis1, axis2, paddle1, paddle2,
    output reg [7:0] result,
    output reg       eoc
);

reg  [6:0] count;
reg        selected;
wire [7:0] position = (selected ? axis2 : axis1) ^ 8'h80;
wire [9:0] scaled = {1'b0,position,1'b0} + {2'b0,position} + 10'd3;
wire [7:0] analog_value = 8'he0 - scaled[9:2];
wire [7:0] paddle_value = selected ? paddle2 : paddle1;

always @(posedge clk) begin
    if (rst) begin
        count    <= 0;
        selected <= 0;
        result   <= 8'hff;
        eoc      <= 1;
    end else if (start) begin
        selected <= channel;
        count    <= 7'd66;
    end else if (cen && count != 0) begin
        count <= count - 7'd1;
        if (count == 7'd65) eoc <= 0;
        if (count == 7'd1) begin
            result <= paddle_mode ? paddle_value : analog_value;
            eoc    <= 1;
        end
    end
end

endmodule
