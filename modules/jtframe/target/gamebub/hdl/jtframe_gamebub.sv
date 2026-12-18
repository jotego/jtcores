// SPDX-License-Identifier: GPL-3.0-or-later
// Flat ports correspond to the interfaces in JTCore.scala.
module jtframe_gamebub #(
    parameter COLOR_BITS = `ifdef GAMEBUB_WIDE 3 `else 4 `endif
) (
    input  wire clock, reset, clocks_clockIn50M,
    output wire clocks_clockOutSystem, clocks_clockOutDisplay, clocks_clockOutSpi, clocks_locked,
    output wire [COLOR_BITS-1:0] video_data_r, video_data_g, video_data_b,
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
`ifdef GAMEBUB_LF_SRAM
    output wire sram_ceN, sram_weN, sram_oeN, sram_dataDir,
    output wire [1:0] sram_writeMaskN,
    output wire [17:0] sram_address,
    output wire [15:0] sram_dataOut,
    input wire [15:0] sram_dataIn,
`endif
    output wire sdram_clock, sdram_cke, sdram_cs, sdram_ras, sdram_cas, sdram_we,
    output wire [1:0] sdram_dqm, sdram_bank,
    output wire [12:0] sdram_address,
    input  wire [15:0] sdram_dataIn,
    output wire [15:0] sdram_dataOut,
    output wire sdram_dataDir
);

wire clk24, clk48, clk96, rst24, rst96;
pll u_pll (
    .refclk(clocks_clockIn50M), .locked(clocks_locked),
    .clk24(clk24), .clk48(clk48), .clk96(clk96),
    .display(clocks_clockOutDisplay), .spi(clocks_clockOutSpi),
    .sdram(sdram_clock)
);
`ifdef JTFRAME_SDRAM96
assign clocks_clockOutSystem = clk96;
`else
assign clocks_clockOutSystem = clk48;
`endif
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
`ifdef JTFRAME_SDRAM96
wire rst48;
jtframe_rst_sync u_rst48 (.clk(clk48), .rst(game_rst), .rst_sync(rst48));
`else
wire rst48 = game_rst;
`endif
`endif
wire [21:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr, prog_addr;
wire [3:0] ba_rd, ba_wr, ba_ack, ba_dst, ba_dok, ba_rdy;
wire [15:0] ba0_din, ba1_din, ba2_din, ba3_din, prog_data, sdram_dout;
wire [1:0] ba0_dsn, ba1_dsn, ba2_dsn, ba3_dsn, prog_ba, prog_mask;
wire prog_we, prog_rd, prog_ack, prog_dst, prog_dok, prog_rdy;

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
// InputBasicV0 provides buttons only. Keep optional pointing devices idle.
`ifdef JTFRAME_MOUSE
wire [15:0] mouse_1p = 0, mouse_2p = 0;
wire [1:0] mouse_strobe = 0;
`endif
`ifdef JTFRAME_LIGHTGUN
wire [8:0] gun_1p_x = 0, gun_1p_y = 0, gun_2p_x = 0, gun_2p_y = 0;
`endif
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
`ifdef JTFRAME_PXLCLK
reg ph24 = 0;
always @(posedge clk24) ph24 <= ~ph24;
jtframe_pxlcen u_cen (.clk(clock), .*);
`endif

`ifdef GAMEBUB_LF_SRAM
wire [8:0] game_hdump, ln_addr;
wire [7:0] game_vrender, ln_v;
wire [15:0] ln_pxl, ln_data, ln_dout;
wire ln_done, ln_hs, ln_vs, ln_lvbl, ln_we, fb_keep;
jtframe_gamebub_lf u_lf (.clk(clock), .rst(game_rst), .*);

`endif
`ifdef GAMEBUB_WIDE
// Fit 416 pixels into the 360-pixel source area of the 2x LCD scaler.
// Retain 45 samples out of every 52, centered on the source pixels.
reg [5:0] x_acc;
wire [6:0] next_x = x_acc + 7'd45;
wire keep_pixel = next_x >= 52;
always @(posedge clock) begin
    if (game_rst || !LHBL) x_acc <= 26;
    else if (pxl_cen) x_acc <= keep_pixel ? next_x - 7'd52 : next_x;
end
`else
wire keep_pixel = 1'b1;
`endif
`include "jtframe_game_instance.vh"
`ifdef JTFRAME_SDRAM96
(* IOB = "TRUE" *) reg [15:0] dq_in;
always @(negedge clock) dq_in <= sdram_dataIn;
`else
wire [15:0] dq_in = sdram_dataIn;
`endif

jtframe_board_sdram #(.SDRAMW(22), .MISTER(0)) u_mem (
    .rst(reset), .clk(clock), .clk_dq(clock), .lvbl(LVBL),
    .prog_en(dwnld_busy), .prog_dsn(prog_mask), .dout(sdram_dout),
    .burst_addr(22'd0), .burst_ba(2'd0), .burst_rd(1'b0), .burst_wr(1'b0),
    .burst_din(16'd0), .burst_ack(), .burst_rdy(), .burst_dst(), .burst_dok(),
    .sdram_dq_in(dq_in), .sdram_dq_out(sdram_dataOut), .sdram_dq_oe(sdram_dataDir),
    .sdram_a(sdram_address), .sdram_ba(sdram_bank),
    .sdram_dqml(sdram_dqm[0]), .sdram_dqmh(sdram_dqm[1]),
    .sdram_nwe(sdram_we), .sdram_ncas(sdram_cas), .sdram_nras(sdram_ras),
    .sdram_ncs(sdram_cs), .*
);

assign video_data_r = red[`JTFRAME_COLORW-1 -: COLOR_BITS];
assign video_data_g = green[`JTFRAME_COLORW-1 -: COLOR_BITS];
assign video_data_b = blue[`JTFRAME_COLORW-1 -: COLOR_BITS];
jtframe_gamebub_video #(
    .WIDTH(`ifdef GAMEBUB_WIDE 360 `else `JTFRAME_WIDTH `endif),
    .HEIGHT(`JTFRAME_HEIGHT)
) u_video_out (.clk(clock), .rst(game_rst), .*);

assign audio_left = game_rst ? 16'sd0 : snd_left;
`ifdef JTFRAME_STEREO
assign audio_right = game_rst ? 16'sd0 : snd_right;
`else
assign audio_right = audio_left;
`endif
endmodule
