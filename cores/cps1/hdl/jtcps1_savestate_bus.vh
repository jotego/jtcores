/* SPDX-License-Identifier: GPL-3.0-or-later */

// State image, in 16-bit words. The video renderer keeps scanning during
// transfer, with its DMA held after any current request completes.
localparam [17:0] VRAM_START=18'h08000, CACHE_START=18'h20000,
                  EEPROM_START=18'h21a00,
                  MAIN_REGS=18'h22000, MMR_REGS=18'h22020,
                  DMA_REGS=18'h22040, SOUND_START=18'h23000;
`ifdef CPS15_SAVESTATE
localparam [17:0] EEPROM_REGS=18'h21a80, DSP_START=18'h26000;
localparam [15:0] STATE_QWORDS=16'h9a28; // DSP RAM and registers through 0x2689f
`else
localparam [17:0] EEPROM_REGS=18'h21a40;
localparam [15:0] STATE_QWORDS=16'h8e82; // through 0x23a07
`endif

reg ss_reset;
always @(posedge clk) ss_reset <= rst || rst96 || ss_sound_reset;

wire        ss_main_park, ss_sound_park, ss_resume, ss_hold, ss_replay;
wire        ss_video_idle, ss_word_req, ss_word_wr, ss_word_ack;
wire [17:0] ss_word_addr;
wire [15:0] ss_word_din, ss_word_dout;
`ifdef CPS15_SAVESTATE
wire        ss_dsp_sel  = ss_word_addr[17:12] == DSP_START[17:12];
wire [15:0] ss_dsp_data;
`endif
wire [ 4:0] ss_to_cpu = {ss_main_park, ss_sound_park, ss_resume, ss_hold, ss_replay};
wire        ss_main_park48, ss_sound_park48, ss_resume48, ss_hold48, ss_replay48;
wire        ss_main_entered48, ss_sound_entered48, ss_main_parked48, ss_sound_parked48, ss_replay_done48;
wire        ss_main_entered, ss_sound_entered, ss_main_parked, ss_sound_parked, ss_replay_done;
(* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
reg [4:0] ss_cpu_sync, ss_cpu_latched, ss_game_sync, ss_game_latched;
assign {ss_main_park48, ss_sound_park48, ss_resume48, ss_hold48, ss_replay48} = ss_cpu_latched;
assign {ss_main_entered, ss_sound_entered, ss_main_parked, ss_sound_parked, ss_replay_done} = ss_game_latched;

always @(posedge clk48) begin
    ss_cpu_sync    <= rst48 ? 5'd0 : ss_to_cpu;
    ss_cpu_latched <= ss_cpu_sync;
end
always @(posedge clk) begin
    ss_game_sync    <= {ss_main_entered48, ss_sound_entered48, ss_main_parked48, ss_sound_parked48, ss_replay_done48};
    ss_game_latched <= ss_game_sync;
end

wire        ss_wram_sel   = ss_word_addr < VRAM_START;
wire        ss_vram_sel   = ss_word_addr >= VRAM_START && ss_word_addr < CACHE_START;
wire        ss_cache_sel  = ss_word_addr >= CACHE_START && ss_word_addr < EEPROM_START;
wire        ss_ee_sel     = ss_word_addr >= EEPROM_START && ss_word_addr < EEPROM_REGS;
wire        ss_ee_regs    = ss_word_addr[17:3] == EEPROM_REGS[17:3];
wire        ss_main_regs  = ss_word_addr[17:3] == MAIN_REGS[17:3];
wire        ss_mmr_regs   = ss_word_addr[17:5] == MMR_REGS[17:5];
wire        ss_dma_regs   = ss_word_addr[17:3] == DMA_REGS[17:3];
`ifdef CPS15_SAVESTATE
wire        ss_sound_sel  = ss_word_addr >= SOUND_START && ss_word_addr < 18'h25010;
`else
wire        ss_sound_sel  = ss_word_addr[17:12] == SOUND_START[17:12];
`endif
wire [ 1:0] ss_cache_bank = !ss_word_addr[12] ? 2'd0 : !ss_word_addr[11] ? 2'd1 : 2'd2;
wire [16:0] ss_mem_addr   = ss_vram_sel ? ss_word_addr[16:0] - VRAM_START[16:0] : ss_word_addr[16:0];

wire        ss_slow_req, ss_slow_ack, ss_wram_ack, ss_vram_ack;
wire [15:0] ss_main_data, ss_sound_data, ss_slow_data, ss_wram_data, ss_vram_data,
            ss_cache_data, ss_mmr_data, ss_dma_data, ss_ee_data, ss_ee_regs_data;
reg         ss_local_ack;
wire        ss_local_wr = ss_word_wr && ss_word_req;
wire        ss_work_req = ss_word_req && ss_wram_sel;

always @(posedge clk) ss_local_ack <= ss_word_req && !ss_reset;

assign ss_word_ack  = ss_wram_sel ? ss_wram_ack : ss_vram_sel ? ss_vram_ack :
                      ss_main_regs || ss_sound_sel ? ss_slow_ack : ss_local_ack;
assign ss_word_dout =
`ifdef CPS15_SAVESTATE
                      ss_dsp_sel ? ss_dsp_data :
`endif
                      ss_wram_sel ? ss_wram_data : ss_vram_sel ? ss_vram_data :
                      ss_main_regs || ss_sound_sel ? ss_slow_data :
                      ss_cache_sel ? ss_cache_data : ss_mmr_regs ? ss_mmr_data :
                      ss_dma_regs ? ss_dma_data : ss_ee_sel ? ss_ee_data :
                      ss_ee_regs ? ss_ee_regs_data : 16'd0;

assign ddr_burstcnt = 8'd1;
assign ddr_be = 8'hff;

jtcps1_savestate #(.PAYLOAD_QWORDS(STATE_QWORDS)) u_savestate(
    .clk(clk), .rst(ss_reset), .allow(!ioctl_ram),
    .lvbl(LVBL), .rom_load(ioctl_rom), .rom_wr(ioctl_wr && !ioctl_ram), .rom_data(ioctl_dout),
    .slot(ss_slot), .save(ss_save), .load(ss_load),
    .busy(ss_busy), .info_req(ss_info_req), .info(ss_info),
    .park_main(ss_main_park), .park_sound(ss_sound_park), .resume(ss_resume),
    .main_entered(ss_main_entered), .sound_entered(ss_sound_entered),
    .main_parked(ss_main_parked), .sound_parked(ss_sound_parked),
    .hold_video(ss_hold), .replay(ss_replay), .video_idle(ss_video_idle), .replay_done(ss_replay_done),
    .word_req(ss_word_req), .word_wr(ss_word_wr), .word_addr(ss_word_addr),
    .word_din(ss_word_din), .word_dout(ss_word_dout), .word_ack(ss_word_ack),
    .ddr_addr(ddr_addr), .ddr_din(ddr_din), .ddr_rd(ddr_rd), .ddr_we(ddr_we),
    .ddr_busy(ddr_busy), .ddr_dout(ddr_dout), .ddr_dout_ready(ddr_dout_ready)
);

jtcps1_ss_cdc u_ss_cdc(
    .clk(clk), .rst(ss_reset), .req(ss_word_req && (ss_main_regs || ss_sound_sel)),
    .ack(ss_slow_ack), .dout(ss_slow_data),
    .clk_slow(clk48), .rst_slow(rst48), .slow_req(ss_slow_req),
    .slow_dout(ss_main_regs ? ss_main_data : ss_sound_data)
);
