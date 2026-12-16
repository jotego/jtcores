/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, flip=0, bank=0;
reg [1:0] div=0;
wire cen = div==3;
wire [8:0] h,v,next_v;
wire [15:2] bg_addr;
wire bg_cs, tile_cs;
reg [15:2] held_bg;
reg [10:0] held_tile;
reg [4:0] bg_wait=0, tile_wait=0;
wire bg_ok = bg_cs && bg_wait==1;
wire tile_ok = tile_cs && tile_wait==1;
wire [9:0] tx_addr;
wire [10:0] tile_addr;
wire [7:0] lookup, rgb, red, green, blue;
wire lh,lv,hs,vs,hinit,irq,run_io;
reg [31:0] bitmap;
reg [15:0] attr, tile;
reg [3:0] color,r,g,b;
wire [7:0] obj = h==17 ? 8'h25 : 8'hff;
wire [2:0] hs_out,vs_out;
integer i,j,x,y,row,col,index,pen,bitpos,line,frame;
integer hcount[0:2],vcount[0:2];
reg [7:0] code, bits, tag, expect_rgb;
reg [3:0] bg;

always #1 clk=~clk;

function [7:0] pattern(input integer a);
    pattern = (a*37) ^ (a>>3) ^ (a>>6) ^ 8'h53;
endfunction

function [7:0] dac(input [3:0] d);
    dac = d[0]*14+d[1]*31+d[2]*67+d[3]*143;
endfunction

always @(posedge clk) begin
    div <= div+1'b1;
    attr <= {pattern(1024+tx_addr),pattern(tx_addr)};
    tile <= {pattern({tile_addr[10:3],1'b1,tile_addr[2:0]}),
             pattern({tile_addr[10:3],1'b0,tile_addr[2:0]})};
    bitmap <= {pattern(bg_addr*4+2),pattern(bg_addr*4+3),pattern(bg_addr*4),pattern(bg_addr*4+1)};
    if( bg_cs ) begin
        if( bg_wait==0 ) begin
            held_bg <= bg_addr;
            bg_wait <= 3+bg_addr[5:2];
        end else begin
            if( bg_addr!==held_bg ) $fatal(1,"unstable bitmap address");
            bg_wait <= bg_wait-1;
        end
    end else if( bg_wait!=0 ) $fatal(1,"dropped bitmap request");
    if( tile_cs ) begin
        if( tile_wait==0 ) begin
            held_tile <= tile_addr;
            tile_wait <= 4+tile_addr[6:3];
        end else begin
            if( tile_addr!==held_tile ) $fatal(1,"unstable tile address");
            tile_wait <= tile_wait-1;
        end
    end else if( tile_wait!=0 ) $fatal(1,"dropped tile request");
    color <= pattern(lookup);
    r <= rgb[7:4];
    g <= rgb[3:0];
    b <= rgb[7:4]^rgb[3:0];
end

jtliblra_video uut(
    .rst         ( rst       ),
    .clk         ( clk       ),
    .pxl_cen     ( cen       ),
    .flip        ( flip      ),
    .pal_bank    ( bank      ),
    .gfx_en      ( 4'hf      ),
    .h           ( h         ),
    .v           ( v         ),
    .vrender     ( next_v    ),
    .hinit       ( hinit     ),
    .vblank      ( irq       ),
    .io_run      ( run_io    ),
    .bg_cs       ( bg_cs     ),
    .bg_ok       ( bg_ok     ),
    .tile_cs     ( tile_cs   ),
    .tile_ok     ( tile_ok   ),
    .bg_addr     ( bg_addr   ),
    .bg_data     ( bitmap    ),
    .tx_addr     ( tx_addr   ),
    .tx_data     ( attr      ),
    .tile_addr   ( tile_addr ),
    .tile_data   ( tile      ),
    .lookup_addr ( lookup    ),
    .lookup_data ( color     ),
    .obj_color   ( obj       ),
    .rgb_addr    ( rgb       ),
    .r_data      ( r         ),
    .g_data      ( g         ),
    .b_data      ( b         ),
    .red         ( red       ),
    .green       ( green     ),
    .blue        ( blue      ),
    .LHBL        ( lh        ),
    .LVBL        ( lv        ),
    .HS          ( hs        ),
    .VS          ( vs        )
);

genvar k;
generate for(k=0;k<3;k=k+1) begin : offsets
    localparam [3:0] OFFSET = k==0 ? 8 : k==1 ? 0 : 7;
    jtframe_resync u_sync(
    .clk     ( clk       ),
    .pxl_cen ( cen       ),
    .hs_in   ( hs        ),
    .vs_in   ( vs        ),
    .LVBL    ( lv        ),
    .LHBL    ( lh        ),
    .hoffset ( OFFSET    ),
    .voffset ( OFFSET    ),
    .hs_out  ( hs_out[k] ),
    .vs_out  ( vs_out[k] )
    );
    initial u_sync.field = 0;
end endgenerate

task check_pixel;
    begin
        x = flip ? 287-h : h;
        y = flip ? 223-v : v;
        col = x/8-2;
        row = y/8+2;
        index = (col & 32) ? row+(col & 31)*32 : col+row*32;
        code = pattern(index);
        tag = pattern(index+1024);
        bits = pattern(code*16+(x%8<4 ? 8 : 0)+y%8);
        bitpos = 3-x%4;
        pen = {bits[bitpos+4],bits[bitpos]};
        if( lookup!=={tag[5:0],pen[1:0]} )
            $fatal(1,"tile x=%d y=%d expected %h got %h",x,y,{tag[5:0],pen[1:0]},lookup);
        bg = pattern(512+288*y+x);
        if( uut.bg!==bg ) $fatal(1,"background x=%d y=%d",x,y);
        expect_rgb = pen ? 112+(pattern((tag%64)*4+pen)%16) : 96+bg;
        if( bank ) expect_rgb = expect_rgb+128;
        if( h==17 ) expect_rgb = 8'h25;
        if( rgb!==expect_rgb ) $fatal(1,"palette x=%d y=%d",x,y);
    end
endtask

initial begin
    repeat(8) @(negedge clk);
    rst = 0;
    while(!run_io) @(negedge clk);
    for( frame=0; frame<4; frame=frame+1 ) begin
        for( j=0; j<3; j=j+1 ) vcount[j]=0;
        for( line=0; line<264; line=line+1 ) begin
            for( j=0; j<3; j=j+1 ) hcount[j]=0;
            for( i=0; i<384; i=i+1 ) begin
                if( h!==i || (i<322 && v!==line) || hinit!==(i==322) )
                    $fatal(1,"raster h=%d v=%d line=%d",h,v,line);
                if( hs!==(i>=322 && i<350) || vs!==((i<350 ? line : line+1)>=241 && (i<350 ? line : line+1)<244) )
                    $fatal(1,"sync h=%d v=%d hs=%b vs=%b",h,v,hs,vs);
                if( irq!==(line==224 && i==0) || run_io!==(line==0 && i==0) )
                    $fatal(1,"line strobe");
                if( frame>=2 ) begin
                    if( i<288 && line<224 ) check_pixel();
                    if( |hs_out && lh || |vs_out && lv ) $fatal(1,"offset sync during active");
                    for( j=0; j<3; j=j+1 ) begin
                        hcount[j]=hcount[j]+hs_out[j];
                        vcount[j]=vcount[j]+vs_out[j];
                    end
                end
                @(negedge clk);
                if( lh!==(i<288) || (i<288 && lv!==(line<224)) ) $fatal(1,"blanking %d %d",i,line);
                if( frame>=2 && lh && lv ) begin
                    if( {red,green,blue}!=={dac(expect_rgb[7:4]),dac(expect_rgb[3:0]),dac(expect_rgb[7:4]^expect_rgb[3:0])} )
                        $fatal(1,"DAC %d %d",i,line);
                end else if( (!lh || !lv) && {red,green,blue}!==0 ) $fatal(1,"RGB in blanking");
                if( line==230 && i==0 ) begin
                    flip = frame==2;
                    bank = frame==2;
                end
                while(!cen) @(negedge clk);
            end
            if( frame>=2 ) for(j=0;j<3;j=j+1)
                if( hcount[j]!==28 ) $fatal(1,"HS width");
        end
        if( frame>=2 ) for(j=0;j<3;j=j+1)
            if( vcount[j]!==1152 ) $fatal(1,"VS width");
    end
    $display("PASS");
    $finish;
end

initial #4000000 $fatal(1,"raster timeout");

endmodule
