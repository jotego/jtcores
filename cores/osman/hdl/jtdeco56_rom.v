/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 30-11-2026 */

module jtdeco56_rom #(parameter AW=17)(
    input             rst,
    input             clk,
    input             encrypted,
    input             cs,
    input    [AW-1:0] addr,
    output     [10:0] key_addr,
    input      [10:0] physical_addr,
    input      [31:0] decrypted_data,
    output reg [31:0] data,
    output reg        ok,
    output reg        sdr_cs,
    output   [AW-1:0] sdr_addr,
    input      [31:0] sdr_data,
    input             sdr_ok
);

localparam IDLE=2'd0, KEY=2'd1, FETCH=2'd2, HOLD=2'd3;
reg [ 1:0] state;
reg [AW-1:0] word_addr;
wire [10:0] logical_addr = word_addr[10:0];

assign key_addr = state == IDLE ? addr[10:0] : logical_addr;
assign sdr_addr = {word_addr[AW-1:11], encrypted ? physical_addr : logical_addr};

always @(posedge clk) begin
    if (rst) begin
        state     <= IDLE;
        word_addr <= 0;
        sdr_cs    <= 0;
        data      <= 0;
        ok        <= 0;
    end else case (state)
        IDLE: if (cs) begin
            word_addr <= addr;
            sdr_cs    <= !encrypted;
            state     <= encrypted ? KEY : FETCH;
        end
        KEY: begin
            sdr_cs <= 1;
            state  <= FETCH;
        end
        FETCH: if (sdr_ok) begin
            data   <= encrypted ? decrypted_data : sdr_data;
            ok     <= 1;
            sdr_cs <= 0;
            state  <= HOLD;
        end
        HOLD: if (!cs) begin
            ok    <= 0;
            state <= IDLE;
        end
        default: state <= IDLE;
    endcase
end

endmodule
