`timescale 1ns / 1ps

module test;

reg         rst      = 1'b1;
reg         clk      = 1'b0;
reg         snd_cs   = 1'b0;
reg  [ 9:1] cpu_addr = 9'd0;
reg  [31:0] cpu_dout = 32'd0;
reg         cpu_rnw  = 1'b1;
reg  [ 3:0] cpu_we_n = 4'hf;
wire [31:0] cpu_din;
wire        rom_cs;
wire [23:0] rom_addr;
reg  [ 7:0] rom_data = 8'h7e;
wire        rom_ok;
wire signed [15:0] snd_left, snd_right;
reg         cen = 1'b0;
reg         cen_aux = 1'b0;
wire        cen2;
reg  [ 7:0] rom_mem [0:255];
reg         rom_busy = 1'b0;
reg         rom_ok_r = 1'b0;
reg  [23:0] rom_req_addr = 24'd0;
reg  [ 3:0] rom_delay = 4'd0;
integer     ii, offs, early, late, lost, wrong, first;
integer     cen_cnt = 0;
reg         fast_cen = 1'b0;
reg         seq_clr  = 1'b1;
integer     seq_cnt  = 0;
integer     seq_sum  = 0;
reg signed [15:0] seq_first = 16'sd0;
`include "test_tasks.vh"

always #5 clk = ~clk;

assign rom_ok = rom_ok_r;

function [3:0] rom_latency;
    input [23:0] addr;
begin
    rom_latency = 4'd9 + { 2'd0, addr[1:0] };
end
endfunction

always @(posedge clk) begin
    if( rst ) begin
        rom_busy     <= 1'b0;
        rom_ok_r     <= 1'b0;
        rom_req_addr <= 24'd0;
        rom_delay    <= 4'd0;
        rom_data     <= 8'h7e;
    end else if( !rom_cs ) begin
        rom_busy <= 1'b0;
        rom_ok_r <= 1'b0;
        rom_data <= 8'h7e;
    end else if( !rom_busy || rom_req_addr != rom_addr ) begin
        rom_busy     <= 1'b1;
        rom_ok_r     <= 1'b0;
        rom_req_addr <= rom_addr;
        rom_delay    <= rom_latency(rom_addr);
        rom_data     <= 8'h7e;
    end else if( rom_delay != 4'd0 ) begin
        rom_delay <= rom_delay - 4'd1;
        rom_ok_r  <= 1'b0;
        rom_data  <= 8'h7e;
    end else begin
        rom_ok_r <= 1'b1;
        rom_data <= rom_mem[rom_req_addr[7:0]];
    end
end

task tick;
begin
    @(posedge clk);
    #1;
end
endtask

task wait_mix_tick;
    integer kk;
begin
    for( kk=0; kk<2304; kk=kk+1 ) begin
        tick();
    end
end
endtask

task cpu_idle;
begin
    snd_cs   = 1'b0;
    cpu_rnw  = 1'b1;
    cpu_we_n = 4'hf;
    cpu_addr = 9'd0;
    cpu_dout = 32'd0;
end
endtask

task cpu_write16;
    input [8:0] addr;
    input [15:0] data;
    input [1:0] wen;
begin
    @(negedge clk);
    snd_cs   = 1'b1;
    cpu_rnw  = 1'b0;
    cpu_addr = addr;
    cpu_dout = { 16'd0, data };
    cpu_we_n = { 2'b11, wen };
    @(posedge clk);
    #1;
    cpu_idle();
end
endtask

task cpu_write32;
    input [7:0] addr;
    input [31:0] data;
begin
    cpu_write16({ addr, 1'b0 }, data[31:16], 2'b00);
    cpu_write16({ addr, 1'b1 }, data[15:0], 2'b00);
end
endtask

task write_voice0;
    input [2:0] regnum;
    input [31:0] data;
begin
    write_voice(4'd0, regnum, data);
end
endtask

task write_voice;
    input [3:0] ch;
    input [2:0] regnum;
    input [31:0] data;
begin
    cpu_write32({ 1'b0, ch, regnum }, data);
end
endtask

task write_key;
    input [15:0] key;
begin
    cpu_write16({ 8'h80, 1'b0 }, key, 2'b00);
end
endtask

function [31:0] pack_addr;
    input [23:0] addr;
begin
    pack_addr = { addr[15:0], 8'd0, addr[23:16] };
end
endfunction

task check_lr;
    input signed [15:0] exp_l;
    input signed [15:0] exp_r;
    input [255:0] msg;
begin
    assert_msg( snd_left  === exp_l, msg );
    assert_msg( snd_right === exp_r, msg );
end
endtask

task wait_lr;
    input signed [15:0] exp_l;
    input signed [15:0] exp_r;
    input [255:0] msg;
    integer kk;
begin
    for( kk=0; kk<16; kk=kk+1 ) begin
        wait_mix_tick();
        if( snd_left === exp_l && snd_right === exp_r ) begin
            disable wait_lr;
        end
    end
    check_lr( exp_l, exp_r, msg );
end
endtask

always @(posedge clk) begin
    if( rst ) begin
        cen_cnt <= 0;
    end else if( cen ) begin
        cen_cnt <= cen_cnt == 383 ? 0 : cen_cnt + 1;
    end
    if( seq_clr ) begin
        seq_cnt   <= 0;
        seq_sum   <= 0;
        seq_first <= 16'sd0;
    end else if( cen && cen_cnt == 100 && snd_left != 16'sd0 ) begin
        seq_cnt <= seq_cnt + 1;
        seq_sum <= seq_sum + snd_left;
        if( seq_cnt == 0 ) seq_first <= snd_left;
    end
end

task wait_samples;
    input integer count;
    integer kk;
begin
    for( kk=0; kk<count; kk=kk+1 ) begin
        @(posedge clk);
        while( !(cen && cen_cnt == 200) ) @(posedge clk);
    end
    #1;
end
endtask

task set_voice5;
    input [23:0] first_addr;
    input [23:0] last_addr;
begin
    write_voice(4'd5, 3'd1, pack_addr(first_addr));
    write_voice(4'd5, 3'd2, 32'd0);
    write_voice(4'd5, 3'd3, { 16'h1000, 16'h0000 });
    write_voice(4'd5, 3'd4, 32'd0);
    write_voice(4'd5, 3'd5, pack_addr(last_addr));
    write_voice(4'd5, 3'd7, { 16'd512, 16'd512 });
end
endtask

task sync_voice4;
begin
    while( uut.voice != 4'd3 ) tick();
    while( uut.voice != 4'd4 ) tick();
end
endtask

task check_key_phase;
    input        rewrite;
    input [23:0] addr;
    input integer count, sum, head;
begin
    lost  = 0;
    wrong = 0;
    early = -1;
    late  = -1;
    for( offs=0; offs<64; offs=offs+1 ) begin
        set_voice5(24'h400000, 24'h400004);
        write_key(16'h0020);
        wait_samples(7);
        write_key(16'h0000);
        if( !rewrite ) set_voice5(addr, addr + 24'd4);
        wait_samples(3);
        seq_clr = 1'b1;
        tick();
        seq_clr = 1'b0;
        sync_voice4();
        repeat(offs) tick();
        if( rewrite ) set_voice5(addr, addr + 24'd4);
        write_key(16'h0020);
        wait_samples(7);
        if( seq_cnt == 0 ) lost = lost + 1;
        if( seq_cnt != count || seq_sum != sum || seq_first != head ) begin
            wrong = wrong + 1;
            if( early < 0 ) early = offs;
            late = offs;
        end
        write_key(16'h0000);
        wait_samples(2);
    end
    $display("rewrite=%0d: %0d of 64 key-on phases wrong, %0d silent, offsets %0d to %0d",
        rewrite, wrong, lost, early, late);
end
endtask

initial begin
    $dumpfile("test.lxt");
    $dumpvars;
    $dumpon;
end

initial begin
    for( ii=0; ii<256; ii=ii+1 ) begin
        rom_mem[ii] = 8'd0;
    end

    rom_mem[8'd0] = 8'sd10;
    rom_mem[8'd1] = 8'sd20;
    rom_mem[8'd2] = 8'sd30;
    rom_mem[8'd3] = 8'sd40;
    rom_mem[8'd4] = 8'sd50;
    rom_mem[8'd5] = 8'sd60;
    rom_mem[8'd16] = 8'sd7;
    rom_mem[8'd17] = 8'sd9;

    cpu_idle();
    repeat(4) tick();
    rst = 1'b0;
    repeat(4) tick();

    write_voice0(3'd1, pack_addr(24'h400000));
    write_voice0(3'd2, 32'd0);
    write_voice0(3'd3, { 16'h1000, 16'h0000 });
    write_voice0(3'd4, 32'd0);
    write_voice0(3'd5, pack_addr(24'h400004));
    write_voice0(3'd7, { 16'd1024, 16'd512 });
    write_key(16'h0001);
    tick();
    snd_cs   = 1'b1;
    cpu_rnw  = 1'b1;
    cpu_addr = { 8'h80, 1'b0 };
    tick();
    assert_msg(cpu_din == 32'h0000_0001, "key readback must return the selected 16-bit halfword in cpu_din[15:0]");
    cpu_idle();

    wait_lr(16'sd0, 16'sd0, "first output primes the accumulator");
    wait_lr(16'sd10, 16'sd20, "start/volumes sample 0");
    wait_lr(16'sd20, 16'sd40, "sample 1");
    wait_lr(16'sd30, 16'sd60, "sample 2");
    wait_lr(16'sd40, 16'sd80, "sample 3 and end address");
    wait_lr(16'sd0, 16'sd0, "voice must stop after end without loop");

    write_voice0(3'd2, 32'd1);
    write_voice0(3'd3, { 16'h1000, 16'h0001 });
    write_voice0(3'd4, 32'd0);
    write_key(16'h0000);
    wait_mix_tick();
    wait_mix_tick();
    write_key(16'h0001);

    wait_lr(16'sd0, 16'sd0, "key on primes accumulator again");
    wait_lr(16'sd10, 16'sd20, "key on restarts from start");
    wait_lr(16'sd20, 16'sd40, "loop path sample 1");
    wait_lr(16'sd30, 16'sd60, "loop path sample 2");
    wait_lr(16'sd40, 16'sd80, "loop path sample 3");
    wait_lr(16'sd20, 16'sd40, "loop enable wraps to loop address");

    write_voice0(3'd3, { 16'h2000, 16'h0000 });
    write_voice0(3'd2, 32'd0);
    write_voice0(3'd5, pack_addr(24'h400006));
    write_key(16'h0000);
    wait_mix_tick();
    wait_mix_tick();
    write_key(16'h0001);

    wait_lr(16'sd0, 16'sd0, "pitch restart primes accumulator");
    wait_lr(16'sd10, 16'sd20, "pitch sample 0");
    wait_lr(16'sd30, 16'sd60, "step=0x2000 skips one sample");
    wait_lr(16'sd50, 16'sd100, "pitch reaches sample 4");

    write_key(16'h0000);
    wait_lr(16'sd0, 16'sd0, "key off stops the voice");

    write_voice(4'd1, 3'd1, pack_addr(24'h400010));
    write_voice(4'd1, 3'd2, 32'd0);
    write_voice(4'd1, 3'd3, { 16'h1000, 16'h0000 });
    write_voice(4'd1, 3'd4, 32'd0);
    write_voice(4'd1, 3'd5, pack_addr(24'h400012));
    write_voice(4'd1, 3'd7, { 16'd1536, 16'd512 });
    wait_mix_tick();
    write_key(16'h0002);

    wait_lr(16'sd0, 16'sd0, "voice 1 primes the accumulator");
    wait_lr(16'sd7, 16'sd21, "voice 1 cfg address and delayed ROM sample 0");
    wait_lr(16'sd9, 16'sd27, "voice 1 delayed ROM sample 1");

    write_key(16'h0000);
    wait_lr(16'sd0, 16'sd0, "silent before the key-on sweep");

    for( ii=0; ii<4; ii=ii+1 ) rom_mem[8'd32+ii] = 8'd61 + ii;
    fast_cen = 1'b1;
    $dumpoff;
    first = 0;
    check_key_phase(1'b0, 24'h400020, 4, 250, 61);
    first = first + wrong;
    check_key_phase(1'b1, 24'h400020, 4, 250, 61);
    first = first + wrong;
    assert_msg(first == 0, "each key-on must play the whole sample once");

    pass();
end

jtframe_gated_cen #(
    .W      ( 1           ),
    .DEN    ( 3           )
) u_cen(
    .rst    ( rst         ),
    .clk    ( clk         ),
    .busy   ( 1'b0        ),
    .cen    ( cen2        ),
    .fave   (             ),
    .fworst (             )
);

always @(posedge clk) begin
    cen <= 1'b0;
    if( fast_cen ) begin
        cen_aux <= ~cen_aux;
        cen     <= cen_aux;
    end else if(cen2) begin
        if(cen_aux) begin
            cen <= 1'b1;
            cen_aux <= 1'b0;
        end else begin
            cen_aux <= 1'b1;
        end
    end
end

jtcps3_sound uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .snd_cs     ( snd_cs    ),
    .cpu_addr   ( cpu_addr  ),
    .cpu_dout   ( cpu_dout  ),
    .cpu_rnw    ( cpu_rnw   ),
    .cpu_we_n   ( cpu_we_n  ),
    .cpu_din    ( cpu_din   ),
    .rom_cs     ( rom_cs    ),
    .rom_addr   ( rom_addr  ),
    .rom_data   ( rom_data  ),
    .rom_ok     ( rom_ok    ),
    .snd_left   ( snd_left  ),
    .snd_right  ( snd_right )
);

endmodule
