// SPDX-License-Identifier: GPL-3.0-or-later
// Run against both RTL and Vivado functional netlists. See bug.md.
`timescale 1ns/1ps
module sprite_center_tb;

reg clk = 0, rst = 1, hs = 0;
reg [8:0] vdump = 0;
reg [15:0] scan_even = 0, scan_odd = 0, zoom_x, zoom_y;
reg [1:0] width_code, height_code;
wire [11:2] scan_addr;
wire [9:0] hpos;
wire dr_start;
integer tests = 0, errors = 0;

always #5 clk = ~clk;

// Cancel the different horizontal origins and use the same Y origin.
`ifdef RIDERS
jt053244_scan dut(
    .xoffset(10'd922),
`else
jt053246_scan dut(
    .xoffset(10'd62), .half_width(1'b0), .voffset(10'd263),
`endif
    .clk(clk), .rst(rst), .yoffset(10'd0), .ghf(1'b0), .gvf(1'b0),
    .vdump(vdump), .hdump(9'd0), .hs(hs), .debug_bus(8'd0),
    .scan_even(scan_even), .scan_odd(scan_odd), .scan_addr(scan_addr),
    .hpos(hpos), .dr_start(dr_start), .dr_busy(1'b0)
);

// Synchronous object RAM. 913 + 263 + (360 - 512) wraps to zero
// in the scanner's ten-bit vertical arithmetic.
always @(posedge clk) begin
    case (scan_addr[3:2])
        0: begin scan_even <= {4'h8,height_code,width_code,8'd1}; scan_odd <= 0; end
        1: begin scan_even <= 16'd913; scan_odd <= 16'd200; end
        2: begin scan_even <= zoom_y; scan_odd <= zoom_x; end
        3: begin scan_even <= 0; scan_odd <= 0; end
    endcase
end

task check_sprite(input integer zx, zy, scale_x, scale_y);
    integer x, y, line, first_x, first_y;
    begin
        zoom_x = zx;
        zoom_y = zy;
        first_x = 200 - ((scale_x << width_code) >> 2);
        first_y = 360 - ((scale_y << height_code) >> 2);
        x = -1;
        y = -1;
        // Continue through the center if the top edge was missed. This
        // distinguishes a late draw from a completely missing sprite.
        for (line = first_y - 1; line <= 360 && y == -1; line = line + 1) begin
            rst = 1;
            vdump = line;
            repeat (6) @(negedge clk);
            rst = 0;
            hs = 1;
            repeat (2) @(negedge clk);
            hs = 0;
            repeat (16) begin
                @(negedge clk);
                if (dr_start && y == -1) begin
                    x = hpos;
                    y = line;
                end
            end
        end
        tests = tests + 1;
        if (width_code == height_code && zx == 64 && zy == 64)
            $display("Size %0d, first draw (%0d,%0d)", 16 << width_code, x, y);
        if (x !== first_x || y !== first_y) begin
            errors = errors + 1;
            if (errors <= 4)
                $display("%0dx%0d zoom %0d/%0d expected (%0d,%0d) got (%0d,%0d)",
                    16 << width_code, 16 << height_code, zx, zy, first_x, first_y, x, y);
        end
    end
endtask

initial begin
    #300; // Wait for UNISIM startup reset.
    for (integer size = 0; size < 16; size = size + 1) begin
        {height_code,width_code} = size[3:0];
        // Independent expected entries from both zoom tables.
        check_sprite( 64,  64, 32, 32);
        check_sprite( 48,  96, 43, 21);
        check_sprite( 96,  48, 21, 43);
        check_sprite(128,  64, 16, 32);
        check_sprite( 64, 128, 32, 16);
        check_sprite(256, 320,  8,  6);
        check_sprite(320, 256,  6,  8);
    end
    if (errors != 0) $fatal(1, "%0d failures in %0d cases", errors, tests);
    $display("PASS %0d sprite centering cases", tests);
    $finish;
end
endmodule
