/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 15-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, flip=0, stall=0;
reg [2:0] div=0;
reg [8:0] h=322, vrender=260;
wire [12:0] ram_addr;
wire [13:2] rom_addr;
wire [8:0] lut_addr;
wire [7:0] pxl;
wire cs;
reg [7:0] ram[0:8191], ram_data, lut_data, expected[0:287];
reg [31:0] data;
reg [13:2] held;
integer delay=0, frame, line, i, j, k, row, x, y, fx, fy, w, ht;
integer tile, a, b, q, pen, sub, left;
integer cycle=0, scan_max=0, draw_max=0, requests=0, max_requests=0;
wire cen = div==7;
wire hinit = h==322 && !rst;
wire ok = cs && delay==1;

always #1 clk=~clk;

function [7:0] pattern(input integer addr);
    pattern = (addr*41)^(addr>>3)^(addr>>6)^8'hd3;
endfunction

function [7:0] color(input integer addr);
    color = (addr%5==1) ? 8'hff : (addr*17+3)%255;
endfunction

always @(posedge clk) begin
    div <= div+1'b1;
    if( h==322 && div==0 ) begin
        cycle=0;
        if( requests>max_requests ) max_requests=requests;
        requests=0;
    end
    cycle=cycle+1;
    if( !stall && !uut.u_scan.done && cycle>scan_max ) scan_max=cycle;
    if( uut.wr_en && cycle>draw_max ) draw_max=cycle;
    ram_data <= ram[ram_addr];
    lut_data <= color(lut_addr);
    if( cs ) begin
        if( uut.req_x>=288 && uut.req_x<497 ) $fatal(1,"offscreen request");
        if( !delay ) begin
            requests=requests+1;
            held <= rom_addr;
            delay <= stall ? 3100 : 3+(rom_addr%14);
        end else begin
            if( held!==rom_addr ) $fatal(1,"sprite request changed");
            delay <= delay-1;
        end
        for(k=0;k<4;k=k+1)
            data[k*8+:8] <= pattern(rom_addr[13:6]*64+rom_addr[5]*32+k*8+rom_addr[4:2]);
    end else if( delay!=0 ) $fatal(1,"sprite request dropped");
    if( uut.wr && !lut_addr[8] ) $fatal(1,"wrong PROM half");
end

jtliblra_obj uut(
    .rst      ( rst      ),
    .clk      ( clk      ),
    .pxl_cen  ( cen      ),
    .hinit    ( hinit    ),
    .flip     ( flip     ),
    .h        ( h        ),
    .vrender  ( vrender  ),
    .ram_addr ( ram_addr ),
    .ram_data ( ram_data ),
    .rom_addr ( rom_addr ),
    .rom_cs   ( cs       ),
    .rom_ok   ( ok       ),
    .rom_data ( data     ),
    .lut_addr ( lut_addr ),
    .lut_data ( lut_data ),
    .pxl      ( pxl      )
);

task model;
    begin
        for(i=0;i<288;i=i+1) expected[i]=255;
        for(i=0;i<64;i=i+1) begin
            a='hf80+2*i;
            left = ram[a+'h801]+256*ram[a+'h1001]-71;
            w  = ram[a+'h1000]&4 ? 32 : 16;
            ht = ram[a+'h1000]&8 ? 32 : 16;
            fx = (ram[a+'h1000]&1)^flip;
            fy = ((ram[a+'h1000]>>1)&1)^flip;
            row = line-(224-ram[a+'h800]-7-(ht-16));
            if( !(ram[a+'h1001]&2) && row>=0 && row<ht ) begin
                y = fy ? ht-1-row : row;
                for(j=0;j<w;j=j+1) if( left+j>=0 && left+j<288 ) begin
                    x = fx ? w-1-j : j;
                    tile = (ram[a]&~((w/16-1)+2*(ht/16-1)))+x/16+2*(y/16);
                    b = pattern(tile*64+8*((x%16)/4)+32*((y%16)/8)+y%8);
                    q = b>>(3-x%4);
                    pen = ((q>>3)&2)+(q&1);
                    sub = color(256+(ram[a+1]%64)*4+pen);
                    if( sub!=255 ) expected[left+j]=sub;
                end
            end
        end
    end
endtask

initial begin
    for(i=0;i<64;i=i+1) begin
        a='hf80+2*i;
        ram[a]=i*23+7;
        ram[a+1]=i*7+3;
        ram[a+'h800]=i<16 ? 217-((i*37)%201) : 113;
        ram[a+'h1000]=i<16 ? i : 12+i%4;
        b=i==0 ? 59 : i==3 ? 350 : i==9 ? 510 : i==4 ? 47 : i==6 ? 352 : 71+(i*29)%280;
        ram[a+'h801]=b;
        ram[a+'h1001]=b/256+(i==10 ? 2 : 0);
    end
    repeat(8) @(negedge clk);
    rst=0;
    for(frame=0;frame<2;frame=frame+1) begin
        flip=frame;
        for(line=-3;line<224;line=line+1) begin
            vrender=line< -1 ? 265+line : line+1;
            if( line>=0 ) model();
            repeat(384) begin
                while(!cen) @(negedge clk);
                if( line>=0 && h<288 && pxl!==expected[h] )
                    $fatal(1,"flip=%d line=%d x=%d expected=%h got=%h",flip,line,h,expected[h],pxl);
                @(negedge clk);
                h=h==383 ? 0 : h+1'd1;
            end
            if( cs || uut.busy || uut.ready || uut.wr_en || !uut.u_scan.done ) $fatal(1,"line overflow");
        end
    end
    if( max_requests<90 ) $fatal(1,"insufficient sprite density");
    stall=1;
    vrender=0;
    repeat(384) begin
        while(!cen) @(negedge clk);
        @(negedge clk);
        h=h==383 ? 0 : h+1'd1;
    end
    if( !cs ) $fatal(1,"missing delayed request");
    vrender=224;
    stall=0;
    repeat(384) begin
        while(!cen) @(negedge clk);
        @(negedge clk);
        h=h==383 ? 0 : h+1'd1;
        if( uut.busy || uut.ready || uut.wr_en ) $fatal(1,"late tile leaked into next line");
    end
    if( cs ) $fatal(1,"late response not consumed");
    $display("PASS both orientations and late discard, max requests %d scan %d write %d",max_requests,scan_max,draw_max);
    $finish;
end
endmodule
