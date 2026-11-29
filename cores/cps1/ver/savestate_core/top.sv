module top(
    input clk, clk48, rst, pxl_cen, pxl2_cen, turbo,
    input ioctl_rom, ioctl_wr, ioctl_ram,
    input [25:0] ioctl_addr,
    input [7:0] ioctl_dout,
    input [1:0] slot,
    input save, load,
    input [15:0] pad,
    output [1:0] active_slot,
    output busy, info_req,
    output [7:0] info,
    output [28:0] ddr_addr,
    output [63:0] ddr_din,
    output ddr_rd, ddr_we,
    input ddr_busy, ddr_ready,
    input [63:0] ddr_dout,
    input [3:0] ba_ack, ba_dst, ba_rdy, ba_dok,
    input [15:0] data_read,
    output [3:0] ba_rd, ba_wr,
    output [21:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr,
    output [15:0] ba0_din,
    output [1:0] ba0_dsn,
    output [7:0] z80_counter,
    output [15:0] scroll, vram_word,
    output running, replay,
    output [3:0] phase,
    output [3:0] ddr_phase,
    output [17:0] ss_word_addr,
    output [15:0] z80_pc,
    output [22:0] main_pc,
    output [7:0] nvram_byte, main_to_z80,
    output [15:0] dsp_word, dsp_pc, dsp_sample_l, dsp_sample_r,
    output dsp_sample
);

wire [7:0] game_burst, game_be;
wire [28:0] game_addr;
wire [63:0] game_data;
wire game_rd, game_wr, game_busy, game_ready;
wire save_request, load_request;

jtframe_mr_ss_ui controls(
    .clk(clk), .rst(rst), .allow(!busy && !rst && !ioctl_rom),
    .modifier(pad[`JTFRAME_BUTTONS+9]), .start(pad[`JTFRAME_BUTTONS+4]),
    .right(pad[0]), .left(pad[1]), .down(pad[2]), .up(pad[3]),
    .osd_slot(slot), .osd_save(save), .osd_load(load),
    .slot(active_slot), .save(save_request), .load(load_request), .slot_changed()
);

jtframe_mr_ss_ddr arbiter(
    .clk(clk), .rst(rst), .ioctl_rom(ioctl_rom),
    .rom_burst(8'd0), .rom_addr(29'd0), .rom_rd(1'b0), .rom_busy(),
    .rot_addr(29'h04800000), .rot_data(64'h0000123400001234), .rot_be(8'h0f), .rot_wr(pxl_cen),
    .cap_sel(1'b0), .cap_lock(1'b0), .cap_wr(1'b0), .cap_busy(),
    .cap_burst(8'd0), .cap_addr(29'd0), .cap_data(64'd0), .cap_be(8'd0),
    .game_burst(game_burst), .game_addr(game_addr), .game_data(game_data), .game_be(game_be),
    .game_rd(game_rd), .game_wr(game_wr), .game_busy(game_busy), .game_ready(game_ready),
    .ddr_busy(ddr_busy), .ddr_ready(ddr_ready), .ddr_burst(), .ddr_addr(ddr_addr),
    .ddr_data(ddr_din), .ddr_be(), .ddr_rd(ddr_rd), .ddr_wr(ddr_we)
);

`ifdef CPS15_SAVESTATE
jtcps15_game_sdram wrapper(
`else
jtcps1_game_sdram wrapper(
`endif
    .rst(rst), .clk(clk), .rst24(rst), .clk24(clk48), .rst48(rst), .clk48(clk48), .rst96(rst), .clk96(clk),
    .pxl2_cen(pxl2_cen), .pxl_cen(pxl_cen), .red(), .green(), .blue(), .LHBL(), .LVBL(), .HS(), .VS(),
    .cab_1p(4'hf), .coin(4'hf), .joystick1(10'h3ff), .joystick2(10'h3ff),
    .joystick3(10'h3ff), .joystick4(10'h3ff), .dial_x(2'd0), .dial_y(2'd0),
    .joyana_l1(16'd0), .joyana_l2(16'd0), .joyana_l3(16'd0), .joyana_l4(16'd0),
    .joyana_r1(16'd0), .joyana_r2(16'd0), .joyana_r3(16'd0), .joyana_r4(16'd0),
    .snd_en(6'h3f), .snd_vol(8'd0), .snd_vu(), .snd_peak(), .snd_left(), .snd_right(), .sample(),
    .status({18'd0,turbo,13'd0}), .dipsw(32'h00ffffff), .dip_pause(1'b1), .dip_test(1'b1), .service(1'b1), .tilt(1'b1),
    .dip_flip(), .dip_fxlevel(2'd0), .gfx_en(4'hf), .debug_bus(8'd0), .debug_view(),
    .ss_slot(active_slot), .ss_save(save_request), .ss_load(load_request), .ss_busy(busy), .ss_info_req(info_req), .ss_info(info),
    .ddr_burstcnt(game_burst), .ddr_addr(game_addr), .ddr_rd(game_rd), .ddr_we(game_wr), .ddr_be(game_be), .ddr_din(game_data),
    .ddr_busy(game_busy), .ddr_dout(ddr_dout), .ddr_dout_ready(game_ready),
    .ioctl_addr(ioctl_addr), .ioctl_dout(ioctl_dout), .ioctl_wr(ioctl_wr), .ioctl_rom(ioctl_rom), .ioctl_ram(ioctl_ram),
    .ioctl_cart(1'b0), .ioctl_din(nvram_byte), .dwnld_busy(), .data_read(data_read),
    .ba0_addr(ba0_addr), .ba1_addr(ba1_addr), .ba2_addr(ba2_addr), .ba3_addr(ba3_addr),
    .ba_rd(ba_rd), .ba_wr(ba_wr), .ba_dst(ba_dst), .ba_dok(ba_dok), .ba_rdy(ba_rdy), .ba_ack(ba_ack),
    .ba0_din(ba0_din), .ba0_dsn(ba0_dsn), .ba1_din(), .ba2_din(), .ba3_din(), .ba1_dsn(), .ba2_dsn(), .ba3_dsn(),
    .prog_data(), .prog_rdy(1'b1), .prog_ack(1'b1), .prog_dst(1'b1), .prog_dok(1'b1),
    .prog_ba(), .prog_we(), .prog_rd(), .prog_mask(), .prog_addr()
);

`ifdef CPS15_SAVESTATE
assign z80_counter = wrapper.u_game.u_sound.u_z80ram.mem[16];
assign main_to_z80 = wrapper.u_game.u_sound.u_z80ram.mem[18];
assign dsp_word = wrapper.u_game.u_sound.u_dsp16.u_ram.ram[0];
assign dsp_pc = wrapper.u_game.u_sound.u_dsp16.u_rom_aau.pc;
assign dsp_sample_l = wrapper.u_game.qsnd_l;
assign dsp_sample_r = wrapper.u_game.qsnd_r;
assign dsp_sample = wrapper.u_game.u_sound.u_dspcen.cnt==0;
assign running = !wrapper.u_game.rst;
`else
assign z80_counter = wrapper.u_game.u_sound.u_ram.mem[16];
assign main_to_z80 = 0;
assign dsp_word = 0;
assign dsp_pc = 0;
assign dsp_sample_l = 0;
assign dsp_sample_r = 0;
assign dsp_sample = 0;
assign running = !wrapper.u_game.rst && !(|wrapper.u_game.rst_snd);
`endif
assign scroll = wrapper.u_game.u_video.u_mmr.hpos1;
assign vram_word = {wrapper.u_game.u_ram.u_vram.gen_vram[0].u_ram.u_hi.u_ram.mem['h100],
                    wrapper.u_game.u_ram.u_vram.gen_vram[0].u_ram.u_lo.u_ram.mem['h100]};
assign replay = wrapper.u_game.ss_replay;
assign phase = wrapper.u_game.u_savestate.phase;
assign ddr_phase = wrapper.u_game.u_savestate.u_ddr.phase;
assign ss_word_addr = wrapper.u_game.ss_word_addr;
assign z80_pc = wrapper.u_game.u_sound.A;
assign main_pc = wrapper.u_game.u_main.A;
endmodule
