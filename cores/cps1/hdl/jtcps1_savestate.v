/* SPDX-License-Identifier: GPL-3.0-or-later */

module jtcps1_savestate #(
    parameter [15:0] PAYLOAD_QWORDS = 16'h8e82
)(
    input             clk, rst, allow,
    input             lvbl, rom_load, rom_wr,
    input      [ 7:0] rom_data,
    input      [ 1:0] slot,
    input             save, load,
    output            busy,
    output reg        info_req,
    output reg [ 7:0] info,

    output            park_main, park_sound, resume,
    input             main_entered, sound_entered, main_parked, sound_parked,
    output            hold_video, replay,
    input             video_idle, replay_done,

    output            word_req, word_wr,
    output     [17:0] word_addr,
    output     [15:0] word_din,
    input      [15:0] word_dout,
    input             word_ack,

    output     [28:0] ddr_addr,
    output     [63:0] ddr_din,
    output            ddr_rd, ddr_we,
    input             ddr_busy, ddr_dout_ready,
    input      [63:0] ddr_dout
);

localparam [3:0] IDLE=0, WAIT_VBL=1, MAIN=2, SOUND=3, VIDEO=4, START=5,
                 TRANSFER=6, REPLAY=7, RESYNC=8, RELEASE=9;
localparam [1:0] WORD_IDLE=0, WORD_ACCESS=1, WORD_GAP=2, WORD_DONE=3;
localparam [7:0] INFO_LOADED=1, INFO_INVALID=2, INFO_TIMEOUT=3;

reg [3:0] phase;
reg [1:0] active_slot, previous_cmd;
reg       loading, request_main, request_sound;
reg       lvbl_last;
reg [23:0] wait_count;
reg [ 2:0] release_wait;
reg        rom_load_last=0, rom_available=0;
reg [31:0] rom_crc=32'hffffffff;
reg        power_reset=1;

wire state_req, state_wr, state_ack;
wire ddr_running, ddr_complete, ddr_reject;
wire [15:0] state_addr;
wire [63:0] state_din;
reg  [63:0] state_dout;
reg  [ 1:0] word_phase, word_index;

wire [1:0] commands = {load,save};
wire start_command  = (commands==2'b01 || commands==2'b10) && previous_cmd==0;
wire next_vblank    = lvbl_last && !lvbl;
wire waiting        = phase==WAIT_VBL || phase==MAIN || phase==SOUND || phase==VIDEO;
wire timeout        = waiting && (&wait_count);

assign busy       = phase!=IDLE || ddr_running;
assign park_main  = request_main;
assign park_sound = request_sound;
assign resume     = phase==RELEASE;
assign hold_video = phase>=VIDEO && phase<=RESYNC;
assign replay     = phase==REPLAY;

assign word_addr  = {state_addr,word_index};
assign word_din   = state_din[{word_index,4'b0} +: 16];
assign word_req   = word_phase==WORD_ACCESS && state_req;
assign word_wr    = state_wr;
assign state_ack  = word_phase==WORD_DONE;

jtcps1_savestate_ddr #(.PAYLOAD_QWORDS(PAYLOAD_QWORDS)) u_ddr(
    .clk(clk), .rst(power_reset), .cancel(rst || rom_load),
    .save_req(phase==START && !loading), .load_req(phase==START && loading),
    .slot(active_slot), .game_id(~rom_crc),
    .busy(ddr_running), .done(ddr_complete), .rejected(ddr_reject),
    .state_req(state_req), .state_wr(state_wr), .state_addr(state_addr),
    .state_din(state_din), .state_dout(state_dout), .state_ack(state_ack),
    .ddr_addr(ddr_addr), .ddr_din(ddr_din), .ddr_rd(ddr_rd), .ddr_we(ddr_we),
    .ddr_busy(ddr_busy), .ddr_dout(ddr_dout), .ddr_dout_ready(ddr_dout_ready)
);

function [31:0] crc32_byte(input [31:0] previous, input [7:0] data);
    reg [31:0] next_crc;
    integer i;
    begin
        next_crc = previous ^ {24'd0, data};
        for(i=0; i<8; i=i+1)
            next_crc = (next_crc >> 1) ^ (next_crc[0] ? 32'hedb88320 : 32'd0);
        crc32_byte = next_crc;
    end
endfunction

always @(posedge clk) begin
    power_reset  <= 0;
    rom_load_last<= rom_load;
    if(rom_load && !rom_load_last) begin
        rom_available <= 0;
        rom_crc       <= rom_wr ? crc32_byte(32'hffffffff,rom_data) : 32'hffffffff;
    end else if(rom_load && rom_wr) begin
        rom_crc <= crc32_byte(rom_crc,rom_data);
    end else if(rom_load_last && !rom_load) begin
        rom_available <= 1;
    end
end

always @(posedge clk) begin
    info_req     <= 0;
    previous_cmd <= commands;
    lvbl_last    <= lvbl;
    if(rst || rom_load) begin
        phase         <= IDLE;
        request_main  <= 0;
        request_sound <= 0;
        info          <= 0;
        wait_count    <= 0;
        release_wait  <= 0;
    end else if(timeout) begin
        info         <= INFO_TIMEOUT;
        info_req     <= 1;
        phase        <= RELEASE;
        release_wait <= 0;
    end else begin
        if(waiting) wait_count <= wait_count + 1'b1;
        case(phase)
            IDLE: if(start_command && allow && rom_available && !ddr_running) begin
                active_slot <= slot;
                loading     <= load;
                wait_count  <= 0;
                phase       <= WAIT_VBL;
            end
            WAIT_VBL: if(next_vblank) begin
                request_main <= 1;
                wait_count   <= 0;
                phase        <= MAIN;
            end
            MAIN: if(main_parked) begin
                request_sound <= 1;
                wait_count    <= 0;
                phase         <= SOUND;
            end
            SOUND: if(sound_parked) begin
                wait_count <= 0;
                phase      <= VIDEO;
            end
            VIDEO: if(video_idle) phase <= START;
            START: phase <= TRANSFER;
            TRANSFER: if(ddr_complete || ddr_reject) begin
                phase <= ddr_complete && loading ? REPLAY : RESYNC;
                if(ddr_reject) begin
                    info     <= INFO_INVALID;
                    info_req <= 1;
                end
            end
            REPLAY: if(replay_done) begin
                info     <= INFO_LOADED;
                info_req <= 1;
                phase    <= RESYNC;
            end
            RESYNC: if(next_vblank) begin
                release_wait <= 0;
                phase        <= RELEASE;
            end
            RELEASE: begin
                if(!(&release_wait)) release_wait <= release_wait + 1'b1;
                if((&release_wait) && !main_entered && !sound_entered) begin
                    request_main  <= 0;
                    request_sound <= 0;
                    phase         <= IDLE;
                end
            end
            default: phase <= IDLE;
        endcase
    end
end

always @(posedge clk) begin
    if(rst || !state_req) begin
        word_phase <= WORD_IDLE;
        word_index <= 0;
    end else case(word_phase)
        WORD_IDLE: word_phase <= WORD_ACCESS;
        WORD_ACCESS: if(word_ack) begin
            state_dout[{word_index,4'b0} +: 16] <= word_dout;
            word_phase <= (&word_index) ? WORD_DONE : WORD_GAP;
        end
        WORD_GAP: begin
            word_index <= word_index + 1'b1;
            word_phase <= WORD_ACCESS;
        end
        WORD_DONE: ;
    endcase
end

endmodule
