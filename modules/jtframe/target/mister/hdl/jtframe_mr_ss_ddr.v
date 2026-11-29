/* SPDX-License-Identifier: GPL-3.0-or-later */

// All clients use clk_rom. Rotation emits one-cycle write strobes, so
// buffer them while the save-state client owns a command or read response.
// The ROM loader owns the port throughout a download and uses bursts.
module jtframe_mr_ss_ddr(
    input             clk, rst, ioctl_rom,
    input      [ 7:0] rom_burst,
    input      [28:0] rom_addr,
    input             rom_rd,
    output            rom_busy,

    input      [28:0] rot_addr,
    input      [63:0] rot_data,
    input      [ 7:0] rot_be,
    input             rot_wr,

    input             cap_sel, cap_lock, cap_wr,
    input      [ 7:0] cap_burst,
    input      [28:0] cap_addr,
    input      [63:0] cap_data,
    input      [ 7:0] cap_be,
    output            cap_busy,

    input      [ 7:0] game_burst,
    input      [28:0] game_addr,
    input      [63:0] game_data,
    input      [ 7:0] game_be,
    input             game_rd, game_wr,
    output            game_busy, game_ready,

    input             ddr_busy, ddr_ready,
    output     [ 7:0] ddr_burst,
    output     [28:0] ddr_addr,
    output     [63:0] ddr_data,
    output     [ 7:0] ddr_be,
    output            ddr_rd, ddr_wr
);

localparam [2:0] IDLE=0, VIDEO=1, GAME_CMD=2, GAME_READ=3, ROM=4, CAPTURE=5;
localparam integer FIFO_AW=5;
localparam [FIFO_AW:0] FIFO_DEPTH={1'b1,{FIFO_AW{1'b0}}};

reg [2:0] owner;
reg [FIFO_AW-1:0] wr_ptr, rd_ptr;
reg [FIFO_AW:0] count;
reg [61:0] video_fifo[0:FIFO_DEPTH-1];
wire [28:0] pixel_addr;
wire [31:0] pixel_data;
wire        pixel_upper;
assign {pixel_addr,pixel_data,pixel_upper} = video_fifo[rd_ptr];

wire rom_sel   = owner==ROM || (owner==IDLE && ioctl_rom);
wire cap_active = owner==CAPTURE || (owner==IDLE && !ioctl_rom && cap_sel && cap_wr);
wire video_sel = owner==VIDEO || (owner==IDLE && !ioctl_rom && !cap_active && count!=0);
wire game_sel  = owner==GAME_CMD ||
                 (owner==IDLE && !ioctl_rom && !cap_active && count==0 && (game_rd || game_wr));
wire pop       = video_sel && !ddr_busy;
wire push      = rot_wr && !ioctl_rom && (count<FIFO_DEPTH || pop);

assign ddr_burst = rom_sel ? rom_burst : cap_active ? cap_burst : game_sel ? game_burst : 8'd1;
assign ddr_addr  = rom_sel ? rom_addr  : cap_active ? cap_addr  : game_sel ? game_addr  : pixel_addr;
assign ddr_be    = rom_sel ? 8'hff    : cap_active ? cap_be    : game_sel ? game_be    : pixel_upper ? 8'hf0 : 8'h0f;
assign ddr_data  = cap_active ? cap_data : game_sel ? game_data : {pixel_data,pixel_data};
assign ddr_rd    = (rom_sel && rom_rd) || (game_sel && game_rd);
assign ddr_wr    = video_sel || (cap_active && cap_wr) || (game_sel && game_wr);
assign rom_busy  = !rom_sel  || ddr_busy;
assign cap_busy  = !cap_active || ddr_busy;
assign game_busy = !game_sel || ddr_busy;
assign game_ready= ddr_ready && (owner==GAME_READ || (game_sel && game_rd && !ddr_busy));

always @(posedge clk) begin
    if(rst) begin
        owner  <= IDLE;
        wr_ptr <= 0;
        rd_ptr <= 0;
        count  <= 0;
    end else begin
        if(rom_sel) begin
            wr_ptr <= 0;
            rd_ptr <= 0;
            count  <= 0;
        end else begin
            if(push) begin
                video_fifo[wr_ptr] <= {rot_addr,rot_data[31:0],rot_be[7]};
                wr_ptr <= wr_ptr + 1'b1;
            end
            if(pop) rd_ptr <= rd_ptr + 1'b1;
            if(push != pop) count <= push ? count + 1'b1 : count - 1'b1;
        end

        if(owner==ROM) begin
            if(!ioctl_rom && !ddr_busy) owner <= IDLE;
        end else if(owner==GAME_READ) begin
            if(ddr_ready) owner <= IDLE;
        end else if(rom_sel) begin
            owner <= ROM;
        end else if(cap_active) begin
            owner <= cap_lock || ddr_busy ? CAPTURE : IDLE;
        end else if(video_sel) begin
            owner <= ddr_busy ? VIDEO : IDLE;
        end else if(game_sel) begin
            owner <= ddr_busy ? GAME_CMD : game_rd && !ddr_ready ? GAME_READ : IDLE;
        end
    end
end

endmodule
