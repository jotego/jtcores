/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, pxl_cen = 0, flip = 0, wr = 0;
reg [8:0] h = 128, v = 272;
reg [7:0] ly = 16, din = 0, vl = 255;
reg [12:0] addr = 0;
wire [7:0] dout;
wire [13:0] text_addr;
wire [14:0] bg1_addr, index_addr, desc_addr;
wire [16:0] gfx_addr;
wire [11:0] dac;
wire valid;
integer samples = 0, behind = 0, over = 0, top = 0, map = 0;
integer sx, sy;
reg on;
reg mix_test = 0;
reg [11:0] result;

function automatic [7:0] rom(input [14:0] a);
    return (a[7:0] ^ {a[10:8],a[14:10]}) + a[11:4];
endfunction

function automatic [7:0] cells(input [10:0] a);
    if (!a[0]) return a[9:2] + a[8:1];
    return {1'b0,a[6],a[5],a[8],a[10:7] ^ a[4:1]};
endfunction

wire [7:0] text_data = rom({1'b0,text_addr});
wire [7:0] bg1_data = rom(bg1_addr);
wire [7:0] index_byte = 0, tile_data = 0, gfx_data = 8'h34;

jtargus_video_ref uut(.*);

function automatic [7:0] source(input bit tile, input integer x,y);
    integer width, base, code, u, w, offset;
    reg [7:0] attr, pixels;
    begin
        width = tile ? 16 : 8;
        base = 64*(x/width) + 2*(y/width);
        attr = cells(base+1);
        code = cells(base) + (!tile && attr[6] ? 256 : 0);
        u = attr[4] ? width-1-x%width : x%width;
        w = attr[5] ? width-1-y%width : y%width;
        offset = tile ? 128*code + 64*(u/8) : 32*code;
        pixels = rom(offset+4*w+(u%8)/2);
        return {attr[3:0],u[0] ? pixels[3:0] : pixels[7:4]};
    end
endfunction

task automatic tick;
    #2 clk = 1;
    #2 clk = 0;
endtask

task automatic store(input [12:0] a, input [7:0] d);
    addr = a;
    din = d;
    wr = 1;
    tick();
    wr = 0;
    tick();
    if ((a[12:8]==4 || a >= 'h800) && dout !== (a[12:10]==3 ? {d[7:4],4'hf} : d)) $fatal(1,"FAIL readback %h",a);
endtask

task automatic line(input integer line_no, speed);
    reg [7:0] tx, tile, obj;
    reg [11:0] expected, last;
    reg flag, prev;
    integer x, y, pal;
    begin
        prev = 0;
        for (integer p=192; p<=523; p++) begin
            h = p <= 511 ? p : p - 384;
            v = p <= 511 ? line_no : line_no+1;
            ly = line_no;
            vl = mix_test ? 1 : p % 4 == 0 ? 255 : (p*13) & 255;
            if (mix_test && p >= 268 && p % 3 == 2) begin
                store('h401,8'h00);
                store('h401,8'h26);
            end else repeat (speed-1) tick();
            pxl_cen = 1;
            if (p>=267 && p<523) begin
                x = p-267;
                y = line_no & 255;
                if (flip) begin
                    x = 255-x;
                    y = 255-y;
                end
                tx = source(0,x,y);
                tile = source(1,(x+sx)&511,(y+sy)&511);
                if (uut.text_px !== tx || uut.tile_px !== tile)
                    $fatal(1,"FAIL H%d V%d rev%d S%d,%d TX %h/%h tile %h/%h",h,v,flip,sx,sy,uut.text_px,tx,uut.tile_px,tile);
                flag = tx[3:0]!=15 || on;
                obj = vl;
                if (tx[3:0]!=15) begin
                    pal = 768+tx;
                    top++;
                end else if (on && tile[3:0]!=15) begin
                    pal = 256+tile;
                    if (obj[7]) behind++;
                end else begin
                    pal = x[0] ? 4 : 3;
                    map++;
                end
                expected = mix_test ? 12'h9a3 : {pal[7:0],pal[9:8],2'b01};
                if (pal < 512 && (pal<256 || !obj[7]) && obj[3:0]!=15) begin
                    expected = mix_test ? result : {1'b0,obj[6:0],4'h8};
                    over++;
                end
            end
            tick();
            pxl_cen = 0;
            if (p >= 268) begin
                if (dac !== last || valid !== prev)
                    $fatal(1,"FAIL output H%d V%d rev%d dac=%h/%h valid=%b/%b",h,v,flip,dac,last,valid,prev);
                samples++;
            end
            last = expected;
            prev = flag;
        end
    end
endtask

task automatic blend(input [7:0] flags, input [11:0] value);
    integer old;
    begin
        result = value;
        old = over;
        store('h481,flags);
        line(327,2);
        if (old == over) $fatal(1,"FAIL blend coverage");
    end
endtask

initial begin
    tick();
    rst = 0;
    for (integer i=0; i<2048; i++) begin
        store('h1000+i,cells(i));
        store('h1800+i,cells(i));
    end
    for (integer i=0; i<1024; i++) begin
        store('h0800+i,i);
        store('h0c00+i,{i[9:8],6'h10});
    end
    store('h304,8'h95);
    if (uut.u_bg0.u_map.x_scroll[7:0] !== 8'h95) $fatal(1,"FAIL scroll select");
    store('h320,8'h83);
    if (uut.u_bg0.u_map.x_scroll[7:0] !== 8'h83) $fatal(1,"FAIL scroll mirror");
    store('h300,0);
    store('h401,8'h36);
    store('h501,8'h18);
    addr = 'h401;
    tick();
    if (dout !== 8'h36) $fatal(1,"FAIL object palette select");
    store('h4ff,8'h75);
    store('h7ff,8'h58);
    addr = 'h4ff;
    tick();
    if (dout !== 8'h75) $fatal(1,"FAIL high palette select");
    for (integer i=0; i<128; i++) begin
        store('h0400+i,i%16==15 ? 0 : i);
        store('h0480+i,i%16==15 ? 0 : 8'h80);
    end
    for (integer j=0; j<64; j++) begin
        sx = (j*23+245) & 511;
        sy = (j*17+201) & 511;
        flip = j[5];
        on = j[4];
        store('h308,sx);
        store('h309,sx>>8);
        store('h30a,sy);
        store('h30b,sy>>8);
        store('h30c,on);
        line(272+((j*13)%224),2+j%3);
    end
    if (samples != 64*256 || !behind || !over || !top || !map) $fatal(1,"FAIL missing coverage");
    mix_test = 1;
    store('h401,8'h26);
    for (integer i=0; i<1024; i++) begin
        store('h0800+i,8'h9a);
        store('h0c00+i,8'h30);
    end
    blend(8'h51,12'h260);
    blend(8'h59,12'hbf0);
    blend(8'h5a,12'hb48);
    blend(8'h5c,12'h7f8);
    $display("PASS Argus four layers, scroll, flips, priority, palette and DAC, %d pixels",samples);
    $finish;
end

endmodule
