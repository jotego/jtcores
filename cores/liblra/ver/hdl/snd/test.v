/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 15-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, cen=0, mw=0, sw=0;
reg [9:0] ma=0, sa=0;
reg [7:0] md=0, sd=0, wave;
wire [7:0] addr;
wire signed [10:0] mix;
integer vol[0:7], freq[0:7], sel[0:7], phase[0:7], pos[0:7];
integer i,j,t=0,expected,rom_mode=0;

always #1 clk=~clk;

function integer sample_at(input integer index);
    case( rom_mode )
        1: sample_at=0;
        2: sample_at=15;
        default: sample_at=((index*11)^(index>>3))&15;
    endcase
endfunction

always @(posedge clk) wave <= 8'hd0 | sample_at(addr);

jtliblra_snd uut(
    .rst       ( rst  ),
    .clk       ( clk  ),
    .cen       ( cen  ),
    .main_we   ( mw   ),
    .snd_we    ( sw   ),
    .main_addr ( ma   ),
    .snd_addr  ( sa   ),
    .main_data ( md   ),
    .snd_data  ( sd   ),
    .wave_addr ( addr ),
    .wave_data ( wave ),
    .mix       ( mix  )
);

task store;
    input integer ch, offset, data;
    begin
        @(negedge clk);
        ma=ch*8+offset;
        sa=ma;
        md=data;
        sd=data;
        mw=ch%2;
        sw=!mw;
        @(negedge clk);
        mw=0;
        sw=0;
        if( ch<8 ) case(offset)
            2: if(pos[ch]!=data) begin
                pos[ch]=data;
                phase[ch]=(phase[ch]&'h3ffff)+((data&31)<<18);
            end
            3: vol[ch]=data&15;
            4: freq[ch]=(freq[ch]&'hfff00)+(data&255);
            5: freq[ch]=(freq[ch]&'hf00ff)+((data&255)<<8);
            6: begin
                sel[ch]=(data>>4)&7;
                freq[ch]=(freq[ch]&'hffff)+((data&15)<<16);
            end
        endcase
    end
endtask

task tick;
    begin
        expected=0;
        for(j=0;j<8;j=j+1) if(vol[j]!=0) begin
            expected=expected+(sample_at(sel[j]*32+phase[j]/262144)-8)*vol[j];
            phase[j]=(phase[j]+freq[j])%8388608;
        end
        @(negedge clk);
        cen=1;
        @(negedge clk);
        cen=0;
        repeat(12) @(negedge clk);
        if(mix!==expected) $fatal(1,"sample %d expected=%d got=%d",t,expected,mix);
        t=t+1;
    end
endtask

initial begin
    for(i=0;i<8;i=i+1) begin
        vol[i]=0; freq[i]=0; sel[i]=0; phase[i]=0; pos[i]=0;
    end
    repeat(4) @(negedge clk);
    rst=0;
    tick();
    for(i=0;i<8;i=i+1) begin
        store(i,3,15);
        store(i,4,43*i+5);
        store(i,5,51*i+3);
        store(i,6,128+i*16+15-i);
        repeat(40) tick();
    end
    store(8,3,0);
    store(9,4,0);
    store(0,2,21);
    repeat(35) tick();
    store(0,2,21);
    store(3,3,0);
    repeat(78) tick();
    store(3,3,15);
    repeat(500) tick();
    rom_mode=1;
    tick();
    if(mix!=-960) $fatal(1,"negative peak");
    rom_mode=2;
    tick();
    if(mix!=840) $fatal(1,"positive peak");
    rst=1;
    repeat(4) @(negedge clk);
    if(mix!==0) $fatal(1,"reset");
    $display("PASS %d mixed samples",t);
    $finish;
end
endmodule
