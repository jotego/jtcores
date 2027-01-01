// SPDX-License-Identifier: GPL-3.0-or-later
// Model only the MMCM outputs needed by this test. No timing model.
`timescale 1ns/1ps
module BUFG(input wire I, output wire O);
assign O = I;
endmodule

module MMCME2_BASE #(
    parameter real CLKIN1_PERIOD=0, CLKFBOUT_MULT_F=0, CLKOUT0_DIVIDE_F=0, CLKOUT5_PHASE=0,
    parameter DIVCLK_DIVIDE=1, CLKOUT1_DIVIDE=1, CLKOUT2_DIVIDE=1,
              CLKOUT3_DIVIDE=1, CLKOUT4_DIVIDE=1, CLKOUT5_DIVIDE=1
)(
    input wire CLKIN1, CLKFBIN, RST, PWRDWN,
    output wire LOCKED, CLKFBOUT, CLKOUT1, CLKOUT2, CLKOUT3, CLKOUT5,
    output reg CLKOUT0=0, CLKOUT4=0
);
assign LOCKED = 1;
assign CLKOUT1 = CLKIN1;
localparam real VCO_NS = CLKIN1_PERIOD * DIVCLK_DIVIDE / CLKFBOUT_MULT_F;
assign #(CLKOUT5_PHASE/360.0 * CLKOUT5_DIVIDE * VCO_NS) CLKOUT5 = CLKIN1;
always #(CLKOUT0_DIVIDE_F * VCO_NS / 2) CLKOUT0 = ~CLKOUT0;
always #(CLKOUT4_DIVIDE * VCO_NS / 2) CLKOUT4 = ~CLKOUT4;
endmodule

module host_tb #(parameter real ACCESS_NS=5.4);
reg clk=0, reset=1, enable=0, wr=0, request=0;
reg [31:0] addr, data;
wire [31:0] result;
wire done, busy, ok, err, ras, cas, we;
localparam LAST_WORD = `ifdef CPS2 'h2001ff `else 65535 `endif;
wire [1:0] cs;
wire [15:0] bus;
wire [1:0] dqm, bank;
wire [12:0] a;
for (genvar i=0; i<2; i=i+1) begin : chip
    // Winbond -6 specifies 60 ns between refresh commands.
    mt48lc16m16a2 #(.mem_sizes(LAST_WORD), .tAC(ACCESS_NS), .tRFC(60.0)) dram(
        .Clk(dut.sdram_clock), .Cke(dut.sdram_cke[i]), .Dq(bus), .Addr(a),
        .Ba(bank), .Cs_n(cs[i]), .Ras_n(ras), .Cas_n(cas), .We_n(we),
        .Dqm(dqm), .downloading(dut.ioctl_rom), .VS(1'b0), .frame_cnt(0)
    );
end
always #(5.0e8/`JTFRAME_MCLK) clk = ~clk;
jtframe_gamebub dut(
    .clock(clk), .clocks_clockIn50M(clk), .reset(reset),
    .host_mem_enable(enable), .host_mem_write(wr), .host_mem_address(addr),
    .host_mem_dataWrite(data), .host_mem_done(done), .host_mem_dataRead(result),
    .host_commandHost_request(request), .host_commandHost_busy(busy),
    .host_commandHost_done(ok), .host_commandHost_error(err),
    .sdram_dq(bus),
    .sdram_cs(cs), .sdram_ras(ras), .sdram_cas(cas), .sdram_we(we),
    .sdram_dqm(dqm), .sdram_address(a), .sdram_bank(bank),
    .input_buttons_a(1'b1), .input_buttons_b(1'b0),
    // Spare action buttons must not alias Start, Coin or Pause on a two-button game.
    .input_buttons_x(1'b1), .input_buttons_y(1'b0),
    .input_buttons_l(1'b1), .input_buttons_r(1'b0),
    .input_buttons_up(1'b0), .input_buttons_down(1'b0),
    .input_buttons_left(1'b0), .input_buttons_right(1'b1),
    .input_buttons_select(1'b1), .input_buttons_start(1'b0)
);

task automatic access_mem(input bit write, input [31:0] address, value);
    @(negedge clk);
    enable = 1; wr = write; addr = address; data = value;
    do @(negedge clk); while (!done);
    enable = 0;
    if (!write && result !== value) $fatal(1,"Read %h expected %h",result,value);
endtask

localparam CMD = 32'hf0000000;
task automatic command(input [15:0] op, input bit expect_error);
    access_mem(1, CMD, op);
    @(negedge clk);
    request = 1;
    @(negedge clk);
    if (!busy) $fatal(1,"Missing busy");
    wait(ok || err);
    if (op == 'h101 && dut.game_rst !== 1'b1) $fatal(1,"Halt acknowledged before reset");
    repeat (3) @(negedge clk);
    if (busy || err !== expect_error || ok === expect_error) $fatal(1,"Command %h failed",op);
    request = 0;
    @(negedge clk);
    if (ok || err) $fatal(1,"Command acknowledgement stuck");
endtask

`ifdef CPS2
`include "cps2.svh"
`else
// Ignore the unused bytes of the last little-endian word.
task automatic load_dip(input [31:0] first, second, size, expected, input bit invalid);
    access_mem(1,CMD+4,2);
    command('h300,0);
    command('h102,1);
    if (size > 0) access_mem(1,32'h14000000,first);
    if (size > 4) access_mem(1,32'h14000004,second);
    access_mem(1,CMD+8,size);
    command('h301,invalid);
    access_mem(0,32'h1000,expected);
    if (dut.ioctl_rom || dut.ioctl_ram || dut.ioctl_wr) $fatal(1,"DIP reached IOCTL");
endtask

integer writes=0, bytes_seen=0;
reg [1:0] expected_bank;
reg [31:0] expected_word;
reg [25:0] expected_addr;
wire [7:0] expected_byte = expected_word[writes%4*8 +: 8];

`ifdef JTFRAME_SDRAM96
// The game must see the previous falling-edge sample after the rising edge.
reg [15:0] dq_sample;
always @(negedge clk) begin
    if (!reset && dut.sdram_dout !== dq_sample) $fatal(1,"SDRAM read phase");
    dq_sample <= bus;
end
`endif

always @(negedge clk) if (!reset && dut.ioctl_rom) begin
    if (dut.ioctl_wr) begin
        if (dut.ioctl_addr !== expected_addr + bytes_seen%4) $fatal(1,"IOCTL address");
        bytes_seen = bytes_seen + 1;
    end
    if ({ras,cas,we} == 3'b100) begin
        if (cs !== {~expected_bank[1],expected_bank[1]} ||
            bank !== {expected_bank[0],expected_addr[10]} || bus !== {2{expected_byte}} ||
            dqm !== (writes%2 ? 2'b01 : 2'b10))
            $fatal(1,"Write %d bank=%d dq=%h dqm=%b",writes,bank,bus,dqm);
        writes = writes+1;
    end else if (bus !== 16'hzzzz) $fatal(1,"DQ driven outside a write");
end

task automatic rom(input [25:0] offset, input [1:0] ba, input [31:0] word);
    integer old;
    old = writes;
    expected_addr = offset; expected_word = word; expected_bank = ba;
    access_mem(1,32'h10000000 + offset,word);
    if (writes != old+4 || bytes_seen != writes || dut.prog_we)
        $fatal(1,"Early ack, %d writes %d IOCTL bytes",writes,bytes_seen);
endtask

initial begin
    // GNG relies on FPGA power-up values for its raster counters.
    dut.u_game.u_game.u_timer.H = 128;
    dut.u_game.u_game.u_timer.V = 250;
    repeat (10) @(negedge clk);
    reset = 0;
    command(0,0); access_mem(0,CMD,1);
    wait(!dut.init);
    access_mem(0,32'h1004,0);
    access_mem(1,32'h1004,1);
    access_mem(0,32'h1004,1);
    if (dut.video_integerScale !== 1) $fatal(1,"Integer scaling");
    access_mem(1,32'h1004,0);
    if (dut.video_integerScale !== 0) $fatal(1,"AR correction");
    command(0,0); access_mem(0,CMD,2);
    command('hffff,1);
    access_mem(1,CMD+4,0);
    command('h300,0);
    rom(0,0,32'h12345678);
    rom('h400,0,32'h13572468);
    rom('h14000,1,32'h9abcdef0);
    rom('h20000,2,32'h76543210);
    rom('h40000,3,32'hfedcba98);
    command('h301,0);
    if (dut.ioctl_rom || !dut.game_rst) $fatal(1,"Unexpected early start");
    load_dip("4321","8765",8,32'h12345678,0);
    load_dip("ffff","ff9f",8,32'hfffff9ff,0);
    load_dip("ffdf",0,4,32'hfffffdff,0);
    load_dip("F8ff",0,4,32'hffffff8f,0);
    load_dip("9fff","xxff",6,32'hfffff9ff,0);
    load_dip("xxF8",0,2,32'hffffff8f,0);
    load_dip("xxG8",0,2,32'hffffff8f,1);
    load_dip("9fff","xxGf",6,32'hffffff8f,1);
    load_dip("x003",0,4,32'hffffff8f,1);
    load_dip("0000",0,3,32'hffffff8f,1);
    load_dip("fdbf",0,4,32'hfffffbdf,0);
    command('h102,0);
    command(0,0); access_mem(0,CMD,3);
    force dut.u_game.main_addr = 0;
    force dut.u_game.main_cs = 1;
    command('h100,0);
    wait(dut.u_game.main_ok === 1'b1);
    @(negedge clk);
    if (dut.u_game.main_data !== 8'h78)
        $fatal(1,"Readback %h, memory %h",dut.u_game.main_data,chip[0].dram.Bank0[0]);
    release dut.u_game.main_cs;
    release dut.u_game.main_addr;
    command(0,0); access_mem(0,CMD,4);
    if (dut.game_rst !== 1'b0 || dut.game_joy1[5:0] !== 6'b101110 ||
        dut.game_coin !== 4'b1110 || dut.game_start !== 4'hf || dut.dip_pause !== 1'b1)
        $fatal(1,"Reset or input mapping");

    // Home transfers focus to the menu. Repeated notifications must not toggle pause.
    access_mem(1,CMD+4,0);
    repeat (2) begin
        command('h200,0);
        command(0,0); access_mem(0,CMD,4);
        if (dut.dip_pause !== 1'b0 || dut.game_rst !== 1'b0) $fatal(1,"Menu pause");
    end
    access_mem(1,CMD+4,1);
    command('h200,0);
    if (dut.dip_pause !== 1'b1 || dut.game_rst !== 1'b0) $fatal(1,"Menu resume");

    if ($test$plusargs("frame")) begin : check_frame
        integer lines, pixels;
        lines = 0;
        pixels = 0;
        @(negedge dut.video_vblank);
        while (!dut.video_vblank) begin
            @(negedge clk);
            if (dut.video_dataEnable) pixels = pixels + 1;
            if (dut.video_hblank && pixels != 0) begin
                if (pixels != 256) $fatal(1,"Line %d has %d pixels",lines,pixels);
                lines = lines+1;
                pixels = 0;
            end
        end
        if (lines != 224) $fatal(1,"Frame has %d lines",lines);
        $display("PASS GNG active video 256 x 224");
    end
    command('h101,0);
    if (dut.game_rst !== 1'b1 || dut.video_dataEnable !== 1'b0 ||
        dut.video_hblank !== 1'b0 || dut.video_vblank !== 1'b1 ||
        dut.audio_left !== 0 || dut.audio_right !== 0) $fatal(1,"Halt");
    command('h100,0);
    repeat (64) @(negedge dut.clk48);
    if (dut.game_rst !== 1'b0) $fatal(1,"Restart after Halt");
    $display("PASS Game Bub GNG host, reset, controls and %0d SDRAM writes",writes);
    $finish;
end
`endif
initial #35000000 $fatal(1,"Timeout");
endmodule
