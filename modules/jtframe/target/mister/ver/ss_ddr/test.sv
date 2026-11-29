/* SPDX-License-Identifier: GPL-3.0-or-later */

module test;

localparam [28:0] GAME = 29'h07c00014, ROM = 29'h06000000, VIDEO = 29'h04800000;
localparam [28:0] CAPTURE = 29'h04900000;

reg clk=0;
always #5 clk = ~clk;

reg rst=1, ioctl_rom=0, rom_rd=0, game_rd=0, game_wr=0;
reg cap_sel=0, cap_lock=0, cap_wr=0;
wire cap_busy;
reg rot_wr=0, ddr_busy=0, ddr_ready=0;
reg [28:0] rot_addr=0;
reg [7:0] rot_be=0;
reg [63:0] rot_data=0;
wire rom_busy, game_busy, game_ready, ddr_rd, ddr_wr;
wire [28:0] ddr_addr;
wire [63:0] ddr_data;
wire [ 7:0] ddr_be, ddr_burst;

jtframe_mr_ss_ddr dut(
    .clk(clk), .rst(rst), .ioctl_rom(ioctl_rom),
    .rom_addr(ROM), .rom_burst(8'd8), .rom_rd(rom_rd), .rom_busy(rom_busy),
    .rot_addr(rot_addr), .rot_data(rot_data), .rot_be(rot_be), .rot_wr(rot_wr),
    .cap_sel(cap_sel), .cap_lock(cap_lock), .cap_wr(cap_wr), .cap_busy(cap_busy),
    .cap_burst(8'd4), .cap_addr(CAPTURE), .cap_data(64'h1234), .cap_be(8'hff),
    .game_addr(GAME), .game_burst(8'd1), .game_be(8'hff), .game_data(64'habcdef),
    .game_rd(game_rd), .game_wr(game_wr), .game_busy(game_busy), .game_ready(game_ready),
    .ddr_busy(ddr_busy), .ddr_ready(ddr_ready), .ddr_burst(ddr_burst),
    .ddr_addr(ddr_addr), .ddr_data(ddr_data), .ddr_be(ddr_be), .ddr_rd(ddr_rd), .ddr_wr(ddr_wr)
);

task automatic pixel(input [28:0] addr, input [31:0] rgb, input [7:0] be);
    rot_wr   = 1;
    rot_addr = addr;
    rot_data = {rgb,rgb};
    rot_be   = be;
    @(negedge clk);
    rot_wr = 0;
endtask

task automatic expect_pixel(input [28:0] addr, input [31:0] rgb, input [7:0] be);
    #1;
    if ({ddr_rd,ddr_wr,ddr_addr,ddr_data,ddr_be,ddr_burst} !== {2'b01,addr,rgb,rgb,be,8'd1})
        $fatal(1, "Wrong pixel at %h", addr);
endtask

initial begin
    repeat(3) @(negedge clk);
    rst = 0;
    ddr_busy = 1;
    game_rd = 1;
    @(negedge clk);
    pixel(VIDEO, 32'h00112233, 8'h0f);
    pixel(VIDEO, 32'h00445566, 8'hf0);
    #1;
    if(!game_busy || !ddr_rd || ddr_wr || ddr_addr!=GAME)
        $fatal(1, "A pixel interrupted a stalled state read");
    ddr_busy = 0;
    @(negedge clk);
    game_rd = 0;
    #1;
    if(ddr_rd || ddr_wr || game_ready) $fatal(1, "Read lost bus before response");
    ddr_ready = 1;
    #1;
    if(!game_ready) $fatal(1, "State read response was misrouted");
    @(negedge clk);
    ddr_ready = 0;
    game_wr = 1;
    expect_pixel(VIDEO, 32'h00112233, 8'h0f);
    @(negedge clk);
    expect_pixel(VIDEO, 32'h00445566, 8'hf0);
    @(negedge clk);
    #1;
    if(game_busy || !ddr_wr || ddr_addr != GAME || ddr_data != 64'habcdef)
        $fatal(1, "State write did not run after video drained");
    @(negedge clk);
    game_wr = 0;

    // A capture burst already on the bus keeps ownership when another
    // client starts requesting service.
    cap_sel = 1;
    cap_lock = 1;
    cap_wr = 1;
    @(negedge clk);
    game_wr = 1;
    #1;
    if(cap_busy || !game_busy || ddr_rd || !ddr_wr || ddr_addr!=CAPTURE || ddr_burst!=4)
        $fatal(1, "State write interrupted a capture burst");
    @(negedge clk);
    cap_wr = 0;
    cap_lock = 0;
    cap_sel = 0;
    @(negedge clk);
    #1;
    if(game_busy || !ddr_wr || ddr_addr!=GAME) $fatal(1, "State port stayed blocked after capture");
    @(negedge clk);
    game_wr = 0;

    // An MRA download owns the port through the full ROM transfer.
    ioctl_rom = 1;
    rom_rd = 1;
    game_rd = 1;
    ddr_ready = 1;
    #1;
    if(rom_busy || !game_busy || game_ready || !ddr_rd || ddr_addr!=ROM || ddr_burst!=8)
        $fatal(1, "ROM traffic was misrouted");
    @(negedge clk);
    ioctl_rom = 0;
    rom_rd = 0;
    ddr_ready = 0;
    @(negedge clk);
    #1;
    if(game_busy || !ddr_rd || ddr_addr!=GAME) $fatal(1, "State port stayed blocked after ROM download");

    $display("PASS");
    $finish;
end

endmodule
