/* SPDX-License-Identifier: GPL-3.0-or-later */

// YM2151 register shadow and replay. Operator envelopes and timer phase
// restart. Track the eight channel key masks and both LFO depth registers.
module jtcps1_ss_fm(
    input             clk, rst, cen,
    input             chip_wr, chip_a0, chip_busy,
    input      [ 7:0] chip_din,
    input             ss_req, ss_wr,
    input      [ 8:0] ss_addr,
    input      [15:0] ss_din,
    output     [15:0] ss_dout,
    input             ss_sel_wr,
    output reg [ 7:0] selected,
    input             replay,
    output            replay_done, replay_active, replay_reset,
    output            replay_wr, replay_a0,
    output     [ 7:0] replay_din
);

localparam [2:0] IDLE=0, RESET=1, FETCH=2, ADDRESS=3, DATA=4, SELECT=5, DONE=6;
localparam [8:0] LAST = 9'd264;

reg [2:0] phase;
reg [8:0] replay_addr;
reg [5:0] reset_count;
reg [264:0] written;
reg [7:0] shadow[0:264];
reg [7:0] shadow_q;

wire [8:0] chip_addr = selected==8'h08 ? {6'b100000, chip_din[2:0]} :
                       selected==8'h19 && chip_din[7] ? LAST : {1'b0, selected};
wire [8:0] shadow_addr = ss_req ? ss_addr : replay_active ? replay_addr : chip_addr;
wire shadow_write = ss_req ? ss_wr : cen && chip_wr && chip_a0 && !replay_active;

assign ss_dout = written[ss_addr] ? {7'd0, 1'b1, shadow_q} : 16'd0;
assign replay_active = phase!=IDLE && phase!=DONE;
assign replay_done = phase==DONE;
assign replay_reset = phase==RESET;
assign replay_wr = phase==ADDRESS || phase==DATA || phase==SELECT;
assign replay_a0 = phase==DATA;
assign replay_din = phase==SELECT ? selected : phase==DATA ? shadow_q :
                    replay_addr==LAST ? 8'h19 : replay_addr[8] ? 8'h08 : replay_addr[7:0];

always @(posedge clk) begin
    shadow_q <= shadow[shadow_addr];
    if(shadow_write) shadow[shadow_addr] <= ss_req ? ss_din[7:0] : chip_din;
    if(rst) begin
        written  <= 0;
        selected <= 0;
        phase    <= IDLE;
    end else begin
        if(shadow_write) written[shadow_addr] <= !ss_req || ss_din[8];
        if(ss_sel_wr) selected <= ss_din[15:8];
        else if(cen && chip_wr && !chip_a0 && !replay_active) selected <= chip_din;

        case(phase)
            IDLE: if(replay) begin
                reset_count <= 0;
                replay_addr <= 0;
                phase       <= RESET;
            end
            RESET: if(cen) begin
                reset_count <= reset_count + 1'b1;
                if(&reset_count) phase <= FETCH;
            end
            FETCH: if(written[replay_addr]) begin
                if(!chip_busy) phase <= ADDRESS;
            end else begin
                replay_addr <= replay_addr + 1'b1;
                if(replay_addr==LAST) phase <= SELECT;
            end
            ADDRESS: if(cen) phase <= DATA;
            DATA: if(cen) begin
                if(replay_addr==LAST) phase <= SELECT;
                else begin
                    replay_addr <= replay_addr + 1'b1;
                    phase       <= FETCH;
                end
            end
            SELECT: if(cen && !chip_busy) phase <= DONE;
            DONE: if(!replay) phase <= IDLE;
            default: phase <= IDLE;
        endcase
    end
end

endmodule
