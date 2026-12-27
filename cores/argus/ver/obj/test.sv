/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, pxl_cen = 0, flip = 0, step_inhibit = 0;
reg list_we = 0;
reg [9:0] list_addr;
reg [7:0] list_data;
wire [8:0] h,v;
wire [7:0] ly, vl;
wire [16:0] rom_addr;
reg [7:0] image [0:65535], last_px;
integer scans = 0, draws = 0, erased = 0, opaque = 0, clipped = 0;

function automatic [7:0] pattern(input [16:0] a);
    pattern = a[7:0] ^ a[15:8] ^ {a[16],a[4:0],a[12:11]} ^ 8'h36;
endfunction

wire [7:0] rom_data = pattern(rom_addr);

jtargus_timer timer(
    .rst(rst), .clk(clk), .pxl_cen(pxl_cen),
    .h(h), .v(v), .ly(ly), .v_active(), .h_window_n(),
    .h8_l(), .csync_n(), .copy_cen(), .line_cen(), .frame_cen()
);
jtargus_obj_ref uut(.*);

function automatic [7:0] field(input integer n, k);
    case (k)
        0: field = n == 94 ? 16 : n < 2 ? 80 : (n * 37 + 3) & 255;
        1: field = n == 94 ? 0 : n < 2 ? 40 : n == 2 ? 251 : n == 3 ? 250 : (n * 11) & 255;
        2: field = {n[4:3],n[1:0],2'b00,n < 90 || n >= 94,n == 3};
        3: field = 13 * n + 5;
        4: field = 7 * n + 1;
    endcase
endfunction

task automatic draw_pixel;
    integer n, u, w, sx, sy, dx, dy, a;
    reg [7:0] attr, pixels;
    reg [3:0] pen;
    begin
        n = step_inhibit ? 0 : draws / 256;
        u = draws % 16;
        w = (draws / 16) % 16;
        attr = field(n,2);
        dx = field(n,1) + u - (attr[0] ? 256 : 0);
        dy = (field(n,0) + w) & 255;
        if (draws == 24575) u = 14;
        sx = attr[4] ? 15-u : u;
        sy = attr[5] ? 15-w : w;
        a = (256 * (attr >> 6) + field(n,3)) * 128 + (sx / 8) * 64 + sy * 4 + (sx % 8) / 2;
        pixels = pattern(a);
        pen = sx % 2 ? pixels[3:0] : pixels[7:4];
        if (uut.x !== ((dx + 256) & 511) || uut.y !== dy || uut.px !== pen)
            $fatal(1,"FAIL draw %d H%0d V%0d X%0d Y%0d pen %h need X%0d Y%0d pen %h",draws,h,v,uut.x,uut.y,uut.px,dx,dy,pen);
        if (dx < 0 || dx >= 256) clipped++;
        else if (attr[1] && pen != 15) begin
            image[dy*256+dx] = (field(n,4) << 4) | pen;
            opaque++;
        end
        draws++;
    end
endtask

task automatic cycle;
    #1 clk = 1;
    #1 clk = 0;
endtask

task automatic scan(input integer pass);
    integer x, y;
    reg [7:0] expected;
    begin
        #1;
        if (uut.draw) draw_pixel();
        if (uut.we == 3) erased++;
        if (h >= 267 || h <= 138) begin
            x = h >= 267 ? h - 267 : h + 117;
            y = h >= 267 ? v - 256 : v - 257;
            if (y >= 16 && y < 240) begin
                if (pass != 0) begin
                    if (flip) begin
                        x = 255 - x;
                        y = 255 - y;
                    end
                    expected = image[256*y+x];
                    if (flip && v == 496 && h == 138) begin
                        if (last_px === expected) $fatal(1,"FAIL indistinct final pair");
                        expected = last_px;
                    end
                    if (pass == 1 && x == 36 && y == 205 && expected !== 8'hab) $fatal(1,"FAIL last sprite pair");
                    last_px = expected;
                    if (vl !== expected) $fatal(1,"FAIL scan pass %d H%0d V%0d got %h expected %h",pass,h,v,vl,expected);
                    image[256*y+x] = 8'hff;
                end
                scans++;
            end
        end
    end
endtask

initial begin
    cycle();
    rst = 0;
    for (integer i=0; i<65536; i++) image[i] = 8'hff;
    for (integer pass=0; pass<4; pass++) begin
        flip = pass == 2;
        scans = 0;
        erased = 0;
        repeat (292*384) begin
            if (v == 496 && h == 160) begin
                if (pass > 0 && draws != 24576) $fatal(1,"FAIL draw span");
                draws = 0;
                step_inhibit = pass == 2;
                list_we = 1;
                for (integer n=0; n<96; n++) begin
                    for (integer k=0; k<5; k++) begin
                        list_addr = 259 + 8*n + k;
                        list_data = field(n,k);
                        cycle();
                    end
                end
                list_we = 0;
            end
            pxl_cen = 0;
            cycle();
            pxl_cen = 1;
            scan(pass);
            cycle();
            pxl_cen = 0;
        end
        if (scans != 57344 || erased != 28672) $fatal(1,"FAIL scan/erase %d %d",scans,erased);
    end
    if (!opaque || !clipped) $fatal(1,"FAIL missing coverage");
    $display("PASS Argus 96 objects, overlap, clipping, mirroring, held step and read before erase");
    $finish;
end

endmodule
