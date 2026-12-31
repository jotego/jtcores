/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, irq_a = 0, vec4 = 0, busrq_n = 1, wait_n = 1;
reg dip_pause = 1;
reg [1:0] div = 0;
reg [7:0] rom[0:127];
wire cen = div == 0;
wire busak_n, rom_cs, rd_n, wr_n, video_cs, snd_cs, flip_cs;
wire [7:0] ram_dout, dout;
wire [16:0] rom_addr;
wire [15:0] addr;
wire [7:0] rom_data = rom_addr == 17'h1cabc ? 8'h59 : rom[rom_addr[6:0]];
integer pc, commands = 0, vectors = 0;
reg snd_l = 0, ack_l = 0;

always #5 clk = !clk;

always @(posedge clk) begin
    div <= div + 2'd1;
    snd_l <= snd_cs;
    ack_l <= uut.ack;
    if (snd_cs && !snd_l) begin
        case (commands)
            0: if (dout !== 8'ha7) $fatal(1, "FAIL joystick");
            1: if (dout !== 8'hcf) $fatal(1, "FAIL RST 08");
            2: if (dout !== 8'hd7) $fatal(1, "FAIL RST 10");
            default: $fatal(1, "FAIL duplicate command");
        endcase
        commands++;
    end
    if (uut.ack && !ack_l) begin
        if (uut.din !== (vectors == 0 ? 8'hcf : 8'hd7)) $fatal(1, "FAIL vector");
        vectors++;
    end
    if (!busak_n && (rom_cs || uut.ram_cs || video_cs || snd_cs || flip_cs))
        $fatal(1, "FAIL select while halted for transfer");
end

wire [12:0] ram_addr;
wire        ram_we;

jtframe_ram #(.AW(13)) u_work(
    .clk  ( clk      ),
    .cen  ( 1'b1     ),
    .addr ( ram_addr ),
    .data ( dout     ),
    .we   ( ram_we   ),
    .q    ( ram_dout )
);

jtargus_main uut(
    .rst        ( rst       ),
    .clk        ( clk       ),
    .cen        ( cen       ),
    .dip_pause  ( dip_pause ),
    .irq_a      ( irq_a     ),
    .vec4       ( vec4      ),
    .wait_n     ( wait_n    ),
    .busrq_n    ( busrq_n   ),
    .busak_n    ( busak_n   ),
    .dma_addr   ( 13'h120b  ),
    .ram_addr   ( ram_addr  ),
    .ram_we     ( ram_we    ),
    .ram_dout   ( ram_dout  ),
    .sys        ( 8'hff     ),
    .joy1       ( 8'ha7     ),
    .joy2       ( 8'hff     ),
    .dsw1       ( 8'hff     ),
    .dsw2       ( 8'hff     ),
    .main_addr  ( rom_addr  ),
    .main_cs    ( rom_cs    ),
    .main_data  ( rom_data  ),
    .video_data ( 8'hb6     ),
    .video_cs   ( video_cs  ),
    .addr       ( addr      ),
    .dout       ( dout      ),
    .rd_n       ( rd_n      ),
    .mreq_n     (            ),
    .wr_n       ( wr_n      ),
    .snd_cs     ( snd_cs    ),
    .flip_cs    ( flip_cs   )
);

task automatic emit(input [7:0] op);
    rom[pc] = op;
    pc++;
endtask

task automatic absolute_op(input [7:0] op, input [15:0] target);
    emit(op);
    emit(target[7:0]);
    emit(target[15:8]);
endtask

task automatic handler(input integer entry, input [7:0] value, input [15:0] dest);
    pc = entry;
    emit('h3e); emit(value);
    absolute_op('h32, dest);
    emit('hfb); emit('hc9);
endtask

initial begin
    pc = 0;
    absolute_op('hc3, 'h0040);
    handler(8, 'hcf, 'he001);
    handler(16, 'hd7, 'he002);
    pc = 64;
    absolute_op('h31, 'he1fe);
    emit('h3e); emit(5);
    absolute_op('h32, 'hc202);
    absolute_op('h3a, 'h8abc);
    absolute_op('h32, 'hf20b);
    absolute_op('h3a, 'hc001);
    absolute_op('h32, 'hc200);
    absolute_op('h3a, 'hd000);
    absolute_op('h32, 'hd001);
    emit('hfb); emit('h76); emit('h76);
    absolute_op('h3a, 'he001);
    absolute_op('h32, 'hc200);
    absolute_op('h3a, 'he002);
    absolute_op('h32, 'hc200);
    emit('h76);
    repeat (32) @(negedge clk);
    rst = 0;
    wait (snd_cs);
    @(negedge clk);
    busrq_n = 0;
    wait (!busak_n);
    repeat (10) @(negedge clk);
    if (ram_dout !== 8'h59) $fatal(1, "FAIL bank 5 to DMA");
    busrq_n = 1;
    wait (video_cs && !rd_n);
    @(negedge clk);
    wait_n = 0;
    repeat (28) begin
        @(negedge clk);
        if (!video_cs || rd_n || addr !== 16'hd000) $fatal(1, "FAIL held read");
    end
    wait_n = 1;
    wait (video_cs && !wr_n);
    if (addr !== 16'hd001 || dout !== 8'hb6) $fatal(1, "FAIL video transfer");
    wait (!uut.u_cpu.halt_n);
    @(negedge clk);
    dip_pause = 0;
    irq_a = 1;
    repeat (8) @(negedge clk);
    irq_a = 0;
    vec4 = 1;
    repeat (8) @(negedge clk);
    dip_pause = 1;
    repeat (80) begin
        @(negedge clk);
        if (!uut.int_n || uut.ack || uut.u_cpu.halt_n || vectors!=0)
            $fatal(1, "FAIL stale interrupt after pause");
    end
    vec4 = 0;
    @(negedge clk);
    irq_a = 1;
    wait (uut.ack);
    @(negedge clk);
    irq_a = 0;
    wait (uut.u_cpu.halt_n);
    wait (!uut.u_cpu.halt_n);
    @(negedge clk);
    vec4 = 1;
    wait (commands == 3);
    repeat (64) @(negedge clk);
    if (vectors != 2 || !uut.int_n) $fatal(1, "FAIL IRQ acknowledge");
    $display("PASS Argus Z80 banked fetch, DMA grant, inputs, WAIT, video access and both IM0 handlers");
    $finish;
end

initial #100000 $fatal(1, "FAIL Z80 timeout at %h", addr);

endmodule
