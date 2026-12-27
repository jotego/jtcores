/* SPDX-FileCopyrightText: 2026 Andrea Bogazzi
 * SPDX-License-Identifier: GPL-3.0-or-later
 * Date: 13-12-2026 */

`timescale 1ns/1ps

module test;

reg clk=0, rst=1, hinit=0, flip=0, active=0, hold_rom=0;
reg pxl_cen=0, start=0;
reg [8:0] v=0, bg_x=0, bg_y=0, fg_x=0, fg_y=0;
wire [15:2] ra;
wire [18:2] ga;
wire [10:0] bg, fg;
wire rcs, gcs;
reg  [31:0] rd, gd;
reg  [31:0] rng=32'h08a1_7153;
reg  [ 3:0] rw=0;
reg  [ 4:0] gw=0;
reg  [15:2] last_ra;
reg  [18:2] last_ga;
wire rok=rcs && rw==0;
wire gok=gcs && gw==0 && !hold_rom;
integer n, x, checks=0, overlap=0, rows=0, columns=0, tiles=0;
reg [10:0] ref_bg, ref_fg;
reg [15:0] fine=0;
reg [21:0] frame[0:76799];
reg flat;
integer y;
wire empty = uut.g_layer[0].wr==uut.g_layer[0].rd &&
             uut.g_layer[1].wr==uut.g_layer[1].rd;

always #5 clk=~clk;

pc080sn uut(
    .rst         ( rst     ),
    .clk         ( clk     ),
    .pxl_cen     ( pxl_cen ),
    .hinit       ( hinit   ),
    .pxl_start   ( start   ),
    .line_active ( active  ),
    .flip        ( flip    ),
    .vdump       ( v       ),
    .bg_hoff     ( bg_x    ),
    .bg_voff     ( bg_y    ),
    .fg_hoff     ( fg_x    ),
    .fg_voff     ( fg_y    ),
    .ram_addr    ( ra      ),
    .ram_cs      ( rcs     ),
    .ram_data    ( rd      ),
    .ram_ok      ( rok     ),
    .rom_addr    ( ga      ),
    .rom_cs      ( gcs     ),
    .rom_data    ( gd      ),
    .rom_ok      ( gok     ),
    .bg_pxl      ( bg      ),
    .fg_pxl      ( fg      )
);

function [31:0] vram(input [13:0] a);
    vram = flat && a[12] ? 0 : a * 32'h97b3_9259 ^ 32'hac92_552c;
endfunction

function [31:0] gfx(input [16:0] a);
    gfx = a * 32'h2371_e329 ^ 32'h1287_c5fa;
endfunction

function [8:0] offset(input [14:0] a);
    reg [31:0] d;
    begin
        d = vram(a[14:1]);
        offset = a[0] ? d[24:16] : d[8:0];
    end
endfunction

function [10:0] pixel(input layer, input [8:0] sx);
    reg [8:0] tx, ty;
    reg [7:0] y;
    reg [31:0] attr, pixels;
    reg [2:0] pos;
    begin
        y = flip ? 255-v : v;
        tx = (flip ? 319-sx : sx) - (layer ? fg_x : bg_x)
             - offset(layer*16384 + 8192 + y);
        ty = y - (layer ? fg_y : bg_y) - offset(layer*16384 + 12288 + (tx>>3));
        attr = vram(layer*8192 + (ty>>3)*64 + (tx>>3));
        pixels = gfx({attr[29:16],ty[2:0]^{3{attr[15]}}});
        pos = tx[2:0] ^ {3{attr[14]}} ^ 3'd1;
        pixel = {attr[6:0],pixels[pos*4+:4]};
    end
endfunction

always @(posedge clk) begin
    if( !rst && uut.rom_done && uut.full[uut.rom_fg] ) $fatal(1,"FIFO overflow");
    rng <= {rng[30:0],rng[31]^rng[21]^rng[1]^rng[0]};
    rd  <= vram(ra);
    gd  <= gfx(ga);
    if( rst || !rcs ) begin
        rw <= 1 + rng[2:0];
    end else if( !rok ) begin
        rw <= rw - 1;
        last_ra <= ra;
    end else begin
        if( ra!==last_ra ) $fatal(1,"RAM address changed while waiting");
        if( ra[14:13]==2'b10 ) rows <= rows+1;
        if( ra[14:13]==2'b11 ) columns <= columns+1;
        if( gcs ) overlap <= overlap+1;
    end
    if( rst || !gcs ) begin
        gw <= 1 + rng[10:7] + rng[15:12];
    end else if( !gok ) begin
        if( gw!=0 ) gw <= gw - 1;
        last_ga <= ga;
    end else begin
        if( ga!==last_ga ) $fatal(1,"ROM address changed while waiting");
        tiles <= tiles+1;
    end
end

initial begin
    if( $bits(uut.rom_addr)!=17 ) $fatal(1,"Expected 14 code bits and 3 tile row bits");
    repeat(5) @(negedge clk);
    rst=0;
    bg_x=9'd497;
    bg_y=9'd13;
    fg_x=9'd102;
    fg_y=9'd508;
    for( n=0; n<=960; n=n+1 ) begin
        active=n<960;
        flat=n<480;
        y=n%240;
        flip=n%480>=240;
        v=y+8;
        for( x=-104; x<320; x=x+1 ) begin
            hold_rom=y==0 && active && x>=80 && x<96;
            repeat(7) @(negedge clk);
            hinit=x==-104;
            start=x==-8;
            pxl_cen=1;
            @(negedge clk);
            hinit=0;
            start=0;
            pxl_cen=0;
            if( active && x==-8 && uut.full!==2'b11 ) $fatal(1,"Incomplete prefetch");
            if( x>=0 ) begin
                ref_bg=active ? pixel(0,x) : 0;
                ref_fg=active ? pixel(1,x) : 0;
                if( bg!==ref_bg || fg!==ref_fg )
                    $fatal(1,"line %d x=%d BG %h/%h FG %h/%h",n,x,bg,ref_bg,fg,ref_fg);
                if( active && !flip ) frame[320*y+x]={bg,fg};
                if( active && flip && {bg,fg}!==frame[76799-320*y-x] )
                    $fatal(1,"Rotation mismatch at %d,%d",x,y);
                checks=checks+2;
            end
        end
        if( active ) begin
            fine[{flip,uut.hscroll[0][2:0]}]=1;
            fine[{flip,uut.hscroll[1][2:0]}]=1;
        end
        if( rcs || gcs || !empty || uut.st!=0 ) $fatal(1,"Missed line deadline");
    end
    if( fine!=16'hffff || rows!=1920 || tiles!=columns || overlap<1000 )
        $fatal(1,"Coverage fine=%h rows=%d columns=%d tiles=%d overlap=%d",fine,rows,columns,tiles,overlap);
    active=1;
    hinit=1;
    hold_rom=1;
    @(negedge clk);
    hinit=0;
    wait( gcs && rcs );
    @(negedge clk);
    active=0;
    hinit=1;
    @(negedge clk);
    hinit=0;
    hold_rom=0;
    repeat(48) begin
        @(negedge clk);
        if( !empty || uut.st!=0 ) $fatal(1,"Stale data on blank line");
    end
    if( rcs || gcs ) $fatal(1,"Read pending after blank line");
    $display("PASS pixels=%d rows=%d columns=%d overlap=%d",checks,rows,columns,overlap);
    $finish;
end

initial #40000000 $fatal(1,"Timeout");
endmodule
