/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 12-12-2026 */

module jttopspe_ctc(
    input            rst, clk, cen, wr,
    input      [7:0] din,
    output     [7:0] dout,
    output reg       tick
);

reg [7:0] prescale;
reg [8:0] period, count;
reg       load, running, divide256, external_count, phase;
wire      elapsed = divide256 ? &prescale : &prescale[3:0];

assign dout = count[7:0];

always @(posedge clk) begin
    tick <= 0;
    if (rst) begin
        prescale       <= 0;
        period         <= 9'd256;
        count          <= 9'd256;
        load           <= 0;
        running        <= 0;
        divide256      <= 0;
        external_count <= 0;
        phase          <= 0;
    end else if (wr && load) begin
        period   <= din == 0 ? 9'd256 : {1'b0, din};
        count    <= din == 0 ? 9'd256 : {1'b0, din};
        prescale <= 0;
        load     <= 0;
        running  <= !external_count;
    end else if (wr && din[0]) begin
        load           <= din[2];
        divide256      <= din[5];
        external_count <= din[6];
        if (din[1] || din[6]) running <= 0;
    end else if (cen && running) begin
        prescale <= prescale + 8'd1;
        if (elapsed) begin
            count <= count - 9'd1;
            if (count == 9'd1) begin
                count <= period;
                phase <= !phase;
                tick  <= phase;
            end
        end
    end
end

endmodule
