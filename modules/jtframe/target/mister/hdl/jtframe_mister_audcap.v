/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 25-11-2026 */

// MiSTer regression audio capture. See doc/hardware-regression.md
module jtframe_mister_audcap #(
    parameter [31:0] BASE    = 32'h3F00_0000,
    parameter        RING_AW = 20,
    parameter        FIFO_AW = 7
)(
    input              rst,
    input              clk,
    input              uio_finish,
    input       [15:0] uio_command,
    input       [ 6:0] uio_words,
    input       [ 7:0] uio_payload,
    input              uio_bad_word,
    output     [159:0] uio_status,
    input              cab_frame_start,
    input       [14:0] cab_frame_index,
    input       [ 2:0] cab_state,
    input              sample, snd_peak,
    input       [15:0] snd_l,
    input       [15:0] snd_r,
    input              ddr_ok,
    input              vcap_sel,
    input              vcap_lock,
    output             vcap_busy,
    input       [ 7:0] vcap_burstcnt,
    input       [28:0] vcap_addr,
    input              vcap_we,
    input       [ 7:0] vcap_be,
    input       [63:0] vcap_din,
    output             ddr_sel,
    output             ddr_lock,
    input              ddr_busy,
    output      [ 7:0] ddr_burstcnt,
    output      [28:0] ddr_addr,
    output             ddr_we,
    output      [ 7:0] ddr_be,
    output      [63:0] ddr_din
);

localparam [15:0] AUD_CTRL=16'h0093;
localparam [ 2:0] CAB_ARMED=1, CAB_RUNNING=2, CAB_DONE=3;
localparam [ 7:0] RING_W=RING_AW[7:0];

reg         running, overrun, fault, sample_l, aud_own, cab_done_l;
reg  [14:0] tag;
reg  [15:0] seq;
reg  [31:0] committed, peak_count;
reg         peak_seen;
reg  [ 9:0] scnt;
reg  [31:0] cycles, period;

reg  [FIFO_AW-1:0] wr_ptr, rd_ptr;
reg         burst;
reg  [ 4:0] beat;
reg  [RING_AW-6:0] bidx;
reg         push;
reg  [63:0] push_data;
wire [63:0] fifo_q;
wire [FIFO_AW-1:0] fill = wr_ptr - rd_ptr;
wire        fifo_full = &fill;
wire        aud_pop   = burst && aud_own && !ddr_busy;
wire        padding   = !running && wr_ptr[4:0]!=0 && !push && !fifo_full;
wire        idle      = !running && fill==0 && !burst && !push;
wire        strobe    = sample && !sample_l;
wire        done_start = cab_state==CAB_DONE && !cab_done_l;
wire        ctrl_cmd  = uio_finish && uio_command==AUD_CTRL && uio_words==7'd2 && !uio_bad_word;
wire        aud_free  = aud_own ? !burst : !vcap_lock;

assign uio_status = { peak_count, period, committed, BASE[31:16],
                      11'd0, 1'b1, idle, fault, overrun, running,
                      8'd1, RING_W, 16'hA0D1 };

assign ddr_sel      = vcap_sel || running || fill!=0 || burst;
assign ddr_lock     = aud_own ? burst : vcap_lock;
assign vcap_busy    = ddr_busy || aud_own;
assign ddr_burstcnt = aud_own ? 8'd32 : vcap_burstcnt;
assign ddr_addr     = aud_own ? BASE[31:3] + {{(29-RING_AW){1'b0}}, bidx, 5'd0} : vcap_addr;
assign ddr_we       = aud_own ? burst : vcap_we;
assign ddr_be       = aud_own ? 8'hff : vcap_be;
assign ddr_din      = aud_own ? fifo_q : vcap_din;

jtframe_dual_ram #(.DW(64),.AW(FIFO_AW)) u_fifo(
    .clk0   ( clk       ),
    .data0  ( push_data ),
    .addr0  ( wr_ptr    ),
    .we0    ( push      ),
    .q0     (           ),
    .clk1   ( clk       ),
    .data1  ( 64'd0     ),
    .addr1  ( aud_pop ? rd_ptr+1'd1 : rd_ptr ),
    .we1    ( 1'b0      ),
    .q1     ( fifo_q    )
);

always @(posedge clk) begin
    if(rst) begin
        running <= 0; overrun <= 0; fault <= 0;
        sample_l <= 0; aud_own <= 0; cab_done_l <= 0;
        tag <= 0; seq <= 0; committed <= 0;
        peak_count <= 0; peak_seen <= 0;
        scnt <= 0; cycles <= 0; period <= 0;
        wr_ptr <= 0; rd_ptr <= 0;
        burst <= 0; beat <= 0; bidx <= 0;
        push <= 0; push_data <= 0;
    end else begin
        sample_l <= sample;
        push     <= 0;
        if(push) wr_ptr <= wr_ptr + 1'd1;

        if(cycles!=32'hffff_ffff) cycles <= cycles + 1'd1;
        if(strobe) begin
            scnt <= scnt + 1'd1;
            if(&scnt) begin
                period <= cycles;
                cycles <= 1;
            end
        end

        cab_done_l <= cab_state==CAB_DONE;
        if(cab_frame_start)      tag <= cab_frame_index + 15'd1;
        if(done_start)           tag <= tag + 15'd1;
        if(cab_state==CAB_ARMED) tag <= 0;

        if(!running || tag==0 || (cab_state!=CAB_RUNNING && !done_start)) begin
            peak_seen <= 0;
        end else if(strobe) begin
            if(snd_peak || peak_seen) peak_count <= peak_count + 1'd1;
            peak_seen <= 0;
        end else if(snd_peak) begin
            peak_seen <= 1;
        end

        if(running && strobe) begin
            if(fifo_full) begin
                overrun <= 1;
            end else begin
                push      <= 1;
                push_data <= {snd_l, snd_r, tag, 1'b1, seq};
            end
            seq <= seq + 1'd1;
        end
        if(padding) begin
            push      <= 1;
            push_data <= 64'd0;
        end
        if(running && !ddr_ok) begin
            fault   <= 1;
            running <= 0;
        end

        if(aud_free) begin
            if(aud_own) begin
                if(vcap_lock) aud_own <= 0;
            end else if(burst) begin
                aud_own <= 1;
            end
        end

        if(!burst && fill>=32) begin
            burst <= 1;
            beat  <= 0;
        end
        if(aud_pop) begin
            rd_ptr <= rd_ptr + 1'd1;
            beat   <= beat + 1'd1;
            if(&beat) begin
                burst     <= 0;
                bidx      <= bidx + 1'd1;
                committed <= committed + 32'd32;
            end
        end

        if(ctrl_cmd) begin
            if(uio_payload[0]) begin
                if(idle) begin
                    running   <= ddr_ok;
                    fault     <= !ddr_ok;
                    overrun   <= 0;
                    seq       <= 0;
                    committed <= 0;
                    peak_count <= 0;
                    peak_seen  <= 0;
                    bidx      <= 0;
                end
            end else begin
                running <= 0;
            end
        end
    end
end

endmodule
