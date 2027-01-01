// SPDX-License-Identifier: GPL-3.0-or-later
// Flat ports correspond to the interfaces in JTCore.scala.
module jtframe_gamebub #(
    parameter COLOR_BITS = `ifdef GAMEBUB_WIDE 3 `else 4 `endif
) (
    input  wire clock, reset, clocks_clockIn50M,
    output wire clocks_clockOutSystem, clocks_clockOutDisplay, clocks_clockOutSpi, clocks_locked,
    output wire [COLOR_BITS-1:0] video_data_r, video_data_g, video_data_b,
    output wire video_dataEnable, video_hblank, video_vblank,
    output wire video_integerScale, video_hdmiNative,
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
`ifdef JTFRAME_LF_BUFFER
    output wire sram_ceN, sram_weN, sram_oeN, sram_dataDir,
    output wire [1:0] sram_writeMaskN,
    output wire [17:0] sram_address,
    output wire [15:0] sram_dataOut,
    input wire [15:0] sram_dataIn,
`endif
    output wire sdram_clock, sdram_ras, sdram_cas, sdram_we,
    output wire [1:0] sdram_cke, sdram_cs,
    output wire [1:0] sdram_dqm, sdram_bank,
    output wire [12:0] sdram_address,
    inout  wire [15:0] sdram_dq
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
reg ph24 = 0;
always @(posedge clk24) ph24 <= ~ph24;

wire [7:0] st_addr, st_dout;
wire init, running, osd_shown, dwnld_busy, ioctl_rom, ioctl_wr;
wire [25:0] ioctl_addr;
wire [7:0] ioctl_dout;
wire ioctl_ram;
wire ioctl_cart = 0;
wire [7:0] ioctl_din;
`ifndef JTFRAME_IOCTL_RD
assign ioctl_din = 8'd0;
`endif
`ifndef JTFRAME_STATUS
assign st_dout = 8'd0;
`endif
wire [31:0] dipsw;
wire game_rst;
`ifdef JTFRAME_CLK48
`ifdef JTFRAME_SDRAM96
wire rst48;
jtframe_rst_sync u_rst48 (.clk(clk48), .rst(game_rst), .rst_sync(rst48));
`else
wire rst48 = game_rst;
`endif
`endif
// Logical address width is independent of the two physical SDRAM devices.
localparam SDRAMW = `ifdef JTFRAME_SDRAM_LARGE 23 `else 22 `endif;
wire cke;
`ifdef JTFRAME_SDRAM_CACHE
localparam SDRAM_CHIPS = 1;
assign sdram_cke = {1'b0,cke};
assign sdram_cs[1] = 1'b1;
`else
localparam SDRAM_CHIPS = 2;
assign sdram_cke = {2{cke}};
`endif
wire [SDRAMW-1:0] ba0_addr, ba1_addr, ba2_addr, ba3_addr, prog_addr;
wire [3:0] ba_rd, ba_wr, ba_ack, ba_dst, ba_dok, ba_rdy;
wire [15:0] ba0_din, ba1_din, ba2_din, ba3_din, prog_data, board_dout;
wire [1:0] ba0_dsn, ba1_dsn, ba2_dsn, ba3_dsn, prog_ba, prog_mask;
wire prog_we, prog_rd, prog_ack, prog_dst, prog_dok, prog_rdy;

`ifdef JTFRAME_SDRAM_CACHE
wire [SDRAMW-1:0] burst_addr;
wire [1:0] burst_ba;
wire [15:0] burst_din;
wire burst_rd, burst_wr, burst_ack, burst_dst, burst_dok, burst_rdy;
`endif

`ifdef JTFRAME_SDRAM96
// Sample at the pad, then align with the controller's rising-edge data valid.
(* IOB = "TRUE" *) reg [15:0] dq_in;
reg [15:0] sdram_dout;
always @(negedge clock) dq_in <= sdram_dq;
always @(posedge clock) sdram_dout <= dq_in;
`elsif JTFRAME_SDRAM_CACHE
// At 48 MHz the first word reaches board_dout one cycle before burst_dst.
reg [15:0] sdram_dout;
always @(posedge clock) sdram_dout <= board_dout;
`else
wire [15:0] sdram_dout = board_dout;
`endif

jtframe_rst_sync u_rst24 (.clk(clk24), .rst(game_rst), .rst_sync(rst24));
jtframe_rst_sync u_rst96 (.clk(clk96), .rst(game_rst), .rst_sync(rst96));
jtframe_gamebub_host u_host (.clk(clock), .*);
assign host_commandCore_request = 0;

wire [3:0] game_start, game_coin;
wire [9:0] buttons = {input_buttons_r, input_buttons_l, input_buttons_y, input_buttons_x,
                      input_buttons_b, input_buttons_a, input_buttons_up, input_buttons_down,
                      input_buttons_left, input_buttons_right};
wire [9:0] game_joy1, game_joy2, game_joy3, game_joy4;
wire [15:0] joyana_l1 = 0, joyana_l2 = 0, joyana_l3 = 0, joyana_l4 = 0;
wire [15:0] joyana_r1 = 0, joyana_r2 = 0, joyana_r3 = 0, joyana_r4 = 0;
wire [1:0] dial_x, dial_y, dip_fxlevel, mouse_strobe;
wire [15:0] mouse_1p, mouse_2p;
wire [8:0] gun_1p_x, gun_1p_y, gun_2p_x, gun_2p_y;
wire [63:0] status = 0;
wire dip_pause, dip_test, game_service, game_tilt;
wire dip_flip, sample, snd_peak;
wire [5:0] snd_en, snd_vu;
wire [7:0] snd_vol, debug_bus, debug_view;
wire [3:0] gfx_en;
wire signed [15:0] snd_left, snd_right, board_left, board_right;
`ifndef JTFRAME_STEREO
assign snd_right = snd_left;
`endif
wire [`JTFRAME_COLORW-1:0] red, green, blue;
wire LHBL, LVBL, hs, vs, pxl_cen, pxl2_cen;
wire [`JTFRAME_COLORW-1:0] board_r, board_g, board_b;
wire base_lhbl, base_lvbl;

`ifdef JTFRAME_LF_BUFFER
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
    if (game_rst || !base_lhbl) x_acc <= 26;
    else if (pxl_cen) x_acc <= keep_pixel ? next_x - 7'd52 : next_x;
end
`else
wire keep_pixel = 1'b1;
`endif
`include "jtframe_game_instance.vh"

jtframe_board #(
    .SDRAMW(SDRAMW), .SDRAM_CHIPS(SDRAM_CHIPS),
    // Reserve all six physical buttons. Start and Select have dedicated inputs.
    .BUTTONS(6), .COLORW(`JTFRAME_COLORW), .MISTER(0),
    .VIDEO_WIDTH(`JTFRAME_WIDTH), .VIDEO_HEIGHT(`JTFRAME_HEIGHT)
) u_board (
    .clk_sys(clock), .clk_dq(clock), .clk_pico(clk24),
    .pll_locked(clocks_locked && !reset), .rst_req(!running),
    .rst(), .rst_n(), .game_rst_n(), .sdram_init(init),
    .core_mod(18'd0), .dipsw(dipsw[23:0]), .led(),
    .capture_pause(1'b0), .cab_active(1'b0), .cab_inputs(21'd0), .cab_dump_pause(1'b0),
    .ps2_kbd_clk(1'b1), .ps2_kbd_data(1'b1), .joy_aux_en(1'b0),
    .board_joystick1({6'd0,buttons}), .board_joystick2(16'd0),
    .board_joystick3(16'd0), .board_joystick4(16'd0),
    .board_start({3'd0,input_buttons_start}), .board_coin({3'd0,input_buttons_select}),
    .game_joystick1(game_joy1), .game_joystick2(game_joy2),
    .game_joystick3(game_joy3), .game_joystick4(game_joy4),
    .bd_mouse_dx(9'd0), .bd_mouse_dy(9'd0), .bd_mouse_f(8'd0),
    .bd_mouse_idx(1'b0), .bd_mouse_st(1'b0), .lightgun_en(),
    .board_paddle_1(8'd0), .board_paddle_2(8'd0), .game_paddle_1(), .game_paddle_2(),
    .spinner_1(9'd0), .spinner_2(9'd0), .uart_rx(1'b1), .uart_tx(),
    .prog_cheat(1'b0), .prog_lock(1'b0), .cheat(32'd0),
    .ioctl_addr(ioctl_addr[12:0]), .ioctl_merged(), .timestamp(32'd0), .target_info(8'd0),
    .prog_dsn(prog_mask),
    .SDRAM_DQ(sdram_dq), .sdram_dout(board_dout),
    .SDRAM_A(sdram_address), .SDRAM_BA(sdram_bank), .SDRAM_CKE(cke),
    .SDRAM_DQML(sdram_dqm[0]), .SDRAM_DQMH(sdram_dqm[1]),
    .SDRAM_nWE(sdram_we), .SDRAM_nCAS(sdram_cas), .SDRAM_nRAS(sdram_ras), .SDRAM_nCS(sdram_cs[SDRAM_CHIPS-1:0]),
    .game_vol(8'h7f), .snd_sample(sample), .snd_lin(snd_left), .snd_rin(snd_right),
    .snd_lout(board_left), .snd_rout(board_right),
    .vertical(), .black_frame(), .osd_rotate(2'd0), .rotate(), .rot_osdonly(),
    .hdmi_arx(), .hdmi_ary(), .game_r(red), .game_g(green), .game_b(blue),
    .base_rgb({board_r,board_g,board_b}), .base_hs(), .base_vs(), .*
);

assign video_data_r = board_r[`JTFRAME_COLORW-1 -: COLOR_BITS];
assign video_data_g = board_g[`JTFRAME_COLORW-1 -: COLOR_BITS];
assign video_data_b = board_b[`JTFRAME_COLORW-1 -: COLOR_BITS];
jtframe_gamebub_video #(
    .WIDTH(`ifdef GAMEBUB_WIDE 360 `else `JTFRAME_WIDTH `endif),
    .HEIGHT(`JTFRAME_HEIGHT)
) u_video_out (.clk(clock), .rst(game_rst), .LHBL(base_lhbl), .LVBL(base_lvbl), .*);

assign audio_left  = game_rst ? 16'sd0 : board_left;
assign audio_right = game_rst ? 16'sd0 : board_right;
endmodule
