// SPDX-License-Identifier: GPL-3.0-or-later
// Flat ports correspond to the interfaces in JTCore.scala.
module jtframe_gamebub (
    input  wire clock, reset, clocks_clockIn50M,
    output wire clocks_clockOutSystem, clocks_clockOutDisplay, clocks_clockOutSpi, clocks_locked,
    output wire [3:0] video_data_r, video_data_g, video_data_b,
    output wire video_dataEnable, video_hblank, video_vblank,
    output wire signed [15:0] audio_left, audio_right,
    input  wire host_mem_enable, host_mem_write,
    input  wire [31:0] host_mem_address, host_mem_dataWrite,
    output wire [31:0] host_mem_dataRead,
    output wire host_mem_done,
    input  wire host_commandHost_request,
    output wire host_commandHost_busy, host_commandHost_done, host_commandHost_error,
    output wire host_commandCore_request,
    input  wire host_commandCore_busy, host_commandCore_done, host_commandCore_error,
    input  wire input_buttons_a, input_buttons_b, input_buttons_x, input_buttons_y,
    input  wire input_buttons_up, input_buttons_down, input_buttons_left, input_buttons_right,
    input  wire input_buttons_l, input_buttons_r, input_buttons_start, input_buttons_select,
    output wire sdram_clock, sdram_cke, sdram_cs, sdram_ras, sdram_cas, sdram_we,
    output wire [1:0] sdram_dqm, sdram_bank,
    output wire [12:0] sdram_address,
    input  wire [15:0] sdram_dataIn,
    output wire [15:0] sdram_dataOut,
    output wire sdram_dataDir
);

wire clk24, clk96, rst24, rst96;
wire clk_rom = clock;
`ifdef JTFRAME_STATUS
wire [7:0] st_addr = 0;
wire [7:0] st_dout;
`endif
wire init, running, dwnld_busy, ioctl_rom, ioctl_wr;
wire [25:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire ioctl_ram;
wire ioctl_cart = 0;
wire [7:0] ioctl_din;
wire [31:0] dipsw;
wire game_rst = reset | init | !running | dwnld_busy;
`ifdef JTFRAME_CLK48
wire clk48 = clock, rst48 = game_rst;
`endif
wire [21:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr, prog_addr;
wire [3:0] ba_rd, ba_wr, ba_ack, ba_dst, ba_dok, ba_rdy;
wire [15:0] ba0_din, ba1_din, ba2_din, ba3_din, prog_data, sdram_dout;
wire [1:0] ba0_dsn, ba1_dsn, ba2_dsn, ba3_dsn, prog_ba, prog_mask;
wire prog_we, prog_rd, prog_ack, prog_dst, prog_dok, prog_rdy;

jtframe_gamebub_pll u_pll (.*);
jtframe_rst_sync u_rst24 (.clk(clk24), .rst(game_rst), .rst_sync(rst24));
jtframe_rst_sync u_rst96 (.clk(clk96), .rst(game_rst), .rst_sync(rst96));
jtframe_gamebub_host u_host (.clk(clock), .*);
assign host_commandCore_request = 0;

wire [3:0] game_start = {3'b111, ~input_buttons_start};
wire [3:0] game_coin  = {3'b111, ~input_buttons_select};
wire [9:0] raw_joy = ~{input_buttons_r, input_buttons_l, input_buttons_y, input_buttons_x,
                         input_buttons_b, input_buttons_a, input_buttons_up, input_buttons_down,
                         input_buttons_left, input_buttons_right};
wire [9:0] game_joy1, game_joy2, game_joy3, game_joy4;
wire [9:0] reordered_joy;
jtframe_joy_reorder u_reorder(
    .raw1(raw_joy), .raw2(10'h3ff), .raw3(10'h3ff), .raw4(10'h3ff),
    .joy1(reordered_joy), .joy2(game_joy2), .joy3(game_joy3), .joy4(game_joy4)
);
wire [15:0] joyana_l1 = 0, joyana_l2 = 0, joyana_l3 = 0, joyana_l4 = 0;
wire [15:0] joyana_r1 = 0, joyana_r2 = 0, joyana_r3 = 0, joyana_r4 = 0;
wire [1:0] dial_x = 0, dial_y = 0, dip_fxlevel = 2;
wire [31:0] status = 0;
wire dip_pause = 1, dip_test = 1, game_service = 1, game_tilt = 1;
wire dip_flip, sample, snd_peak;
wire [5:0] snd_en = '1;
wire [5:0] snd_vu;
wire [7:0] snd_vol = 8'h7f, debug_bus = 0;
wire [7:0] debug_view;
wire [3:0] gfx_en = '1;
wire signed [15:0] snd_left, snd_right;
wire [`JTFRAME_COLORW-1:0] red, green, blue;
wire LHBL, LVBL, hs, vs, pxl_cen, pxl2_cen;
`ifdef JTFRAME_LEVER
localparam LEVER_BIT = `JTFRAME_LEVER + 3;
wire gear_n;
jtframe_lever #(.W(1)) u_lever(
    .rst(game_rst), .clk(clock), .vs(vs), .hold(1'b0),
    .btn_n(reordered_joy[LEVER_BIT]), .lever_n(gear_n)
);
for (genvar i=0; i<10; i=i+1) begin : gen_joy
    assign game_joy1[i] = i == LEVER_BIT ? gear_n : reordered_joy[i];
end
`else
assign game_joy1 = reordered_joy;
`endif
reg ph24 = 0;
always @(posedge clk24) ph24 <= ~ph24;
jtframe_pxlcen u_cen (.clk(clock), .*);

`include "jtframe_game_instance.vh"

jtframe_board_sdram #(.SDRAMW(22), .MISTER(0)) u_mem (
    .rst(reset), .clk(clock), .clk_dq(clock), .lvbl(LVBL),
    .prog_en(dwnld_busy), .prog_dsn(prog_mask), .dout(sdram_dout),
    .burst_addr(22'd0), .burst_ba(2'd0), .burst_rd(1'b0), .burst_wr(1'b0),
    .burst_din(16'd0), .burst_ack(), .burst_rdy(), .burst_dst(), .burst_dok(),
    .sdram_dq_in(sdram_dataIn), .sdram_dq_out(sdram_dataOut), .sdram_dq_oe(sdram_dataDir),
    .sdram_a(sdram_address), .sdram_ba(sdram_bank),
    .sdram_dqml(sdram_dqm[0]), .sdram_dqmh(sdram_dqm[1]),
    .sdram_nwe(sdram_we), .sdram_ncas(sdram_cas), .sdram_nras(sdram_ras),
    .sdram_ncs(sdram_cs), .*
);

assign video_data_r = red[`JTFRAME_COLORW-1 -: 4];
assign video_data_g = green[`JTFRAME_COLORW-1 -: 4];
assign video_data_b = blue[`JTFRAME_COLORW-1 -: 4];
assign video_dataEnable = !game_rst && pxl_cen && LHBL && LVBL;
assign video_hblank = !LHBL;
assign video_vblank = game_rst || !LVBL;
assign audio_left = game_rst ? 16'sd0 : snd_left;
`ifdef JTFRAME_STEREO
assign audio_right = game_rst ? 16'sd0 : snd_right;
`else
assign audio_right = audio_left;
`endif
endmodule
