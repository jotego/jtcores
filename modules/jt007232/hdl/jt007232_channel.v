/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 24-8-2021 */

module jt007232_channel(
    input             rst,
    input             clk,
    input             cen_q,
    // control from MMR
    input      [16:0] rom_start,
    input      [11:0] pre0,
    input      [ 1:0] pre_sel,
    input             loop,
    input             play,
    input             load,

    output reg [16:0] rom_addr,
    output            rom_cs,
    input             rom_ok,
    input      [ 7:0] rom_dout,
    output reg signed [6:0] snd
);

parameter [6:0] OFFSET='h40;

reg  [11:0] cnt;
reg  [16:0] rom_start_l;
wire [16:0] start_addr;
wire        over, valid;
reg         busy, play_l, pend;
reg  [ 1:0] hold;
wire        start;

// counter length is set by an MMR
assign over  = pre_sel[0] ? (&cnt[7:0]) : (pre_sel[1] ? (&cnt[11:8]) : (&cnt));
assign rom_cs = 1'b1;
assign valid  = hold==0 && rom_ok;
assign start  = play || pend;
assign start_addr = play ? rom_start : rom_start_l;

always @(posedge clk, posedge rst) begin
    if( rst ) begin
        cnt  <= 0;
        busy <= 0;
        hold <= 0;
        play_l <= 0;
        pend <= 0;
        rom_start_l <= 0;
        snd  <= 0;
        rom_addr <= 0;
    end else begin
        if( hold!=0 ) hold <= hold-1'd1;
        play_l <= play;
        if( play && !play_l ) pend <= 1;
        if( play ) rom_start_l <= rom_start;
        if( cen_q ) begin
            if( over ) begin
                cnt <= pre0;
                if( busy ) begin
                    if( pre_sel[1] ) begin
                        rom_addr[ 3: 0] <= rom_addr[ 3: 0] + 1'd1;
                        rom_addr[ 7: 4] <= rom_addr[ 7: 4] + 1'd1;
                        rom_addr[11: 8] <= rom_addr[11: 8] + 1'd1;
                        rom_addr[16:12] <= rom_addr[16:12] + 1'd1;
                    end else begin
                        rom_addr <= rom_addr + 1'd1;
                    end
                end
            end else begin
                if( pre_sel[1] ) begin
                    cnt[ 7:0] <= cnt[ 7:0]+1'd1;
                    cnt[11:8] <= cnt[11:8]+1'd1;
                end else begin
                    cnt <= cnt + 1'd1;
                end
            end
            if( valid ) begin
                snd <= rom_dout[6:0]-OFFSET;
                if( busy && rom_dout[7] ) begin
                    if( loop ) begin
                        rom_addr <= rom_start;
                        if( rom_start!=rom_addr ) hold <= 2;
                    end else begin
                        busy     <= 0;
                        rom_addr <= 0;
                        if( rom_addr!=0 ) hold <= 2;
                    end
                end
            end
            pend <= 0;
            if( start ) begin
                busy     <= 1;
                rom_addr <= start_addr;
                if( start_addr!=rom_addr ) hold <= 2;
            end
        end
        if( load ) begin
            cnt <= pre0;
        end
    end
end

endmodule
