/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

module jtbackfi_objrom(
    input             rst, clk,
    input             left_cs, right_cs,
    input      [21:2] left_addr, right_addr,
    output     [31:0] left_data, right_data,
    output            left_ok, right_ok,
    output            rom_cs,
    output     [21:2] rom_addr,
    input      [31:0] rom_data,
    input             rom_ok
);

reg        busy, prefer_right, left_valid, right_valid;
reg [21:2] request_addr, left_reply, right_reply;
reg [31:0] left_saved, right_saved;
reg        left_cs_l, right_cs_l;
reg [21:2] left_addr_l, right_addr_l;

wire left_held = left_cs && left_valid && left_addr == left_reply;
wire right_held = right_cs && right_valid && right_addr == right_reply;
wire left_wait = left_cs && !left_held;
wire right_wait = right_cs && !right_held;
wire rom_done = busy && rom_ok;
wire left_done = rom_done && left_wait && left_addr == request_addr;
wire right_done = rom_done && right_wait && right_addr == request_addr;
wire idle_right = right_wait && (!left_wait || prefer_right);

assign rom_cs     = busy || left_wait || right_wait;
assign rom_addr   = busy ? request_addr : idle_right ? right_addr : left_addr;
// DECO sprites require a low ready cycle when starting a new ROM word.
assign left_ok    = (left_held  || left_done)  && left_cs_l  && left_addr  == left_addr_l;
assign right_ok   = (right_held || right_done) && right_cs_l && right_addr == right_addr_l;
assign left_data  = left_done  ? rom_data : left_saved;
assign right_data = right_done ? rom_data : right_saved;

wire left_pending  = left_wait  && !left_done;
wire right_pending = right_wait && !right_done;
wire grant_right   = right_pending && (!left_pending || prefer_right);

always @(posedge clk) begin
    if (rst) begin
        busy         <= 0;
        request_addr <= 0;
        prefer_right <= 0;
        left_valid   <= 0;
        right_valid  <= 0;
        left_reply   <= 0;
        right_reply  <= 0;
        left_saved   <= 0;
        right_saved  <= 0;
        left_cs_l    <= 0;
        right_cs_l   <= 0;
        left_addr_l  <= 0;
        right_addr_l <= 0;
    end else begin
        left_cs_l    <= left_cs;
        right_cs_l   <= right_cs;
        left_addr_l  <= left_addr;
        right_addr_l <= right_addr;
        left_valid   <= left_held || left_done;
        right_valid  <= right_held || right_done;
        if (left_done) begin
            left_reply <= request_addr;
            left_saved <= rom_data;
        end
        if (right_done) begin
            right_reply <= request_addr;
            right_saved <= rom_data;
        end
        if (!busy || rom_done) begin
            busy <= left_pending || right_pending;
            if (left_pending || right_pending) begin
                request_addr <= grant_right ? right_addr : left_addr;
                prefer_right <= !grant_right;
            end
        end
    end
end

endmodule
