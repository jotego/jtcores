/* SPDX-FileCopyrightText: 2026 Jose Tejada Gomez
 * SPDX-License-Identifier: GPL-3.0-or-later */

`timescale 1ns/1ps

module test;

reg  [ 7:0] x, draw_y, read_y;
reg         row_sel, flip;
wire        fx;
wire [12:0] addr;
wire [ 3:0] cs_n;
wire        pixel_half;

`ifdef ARGUS_GATE_TEST
wire [12:0] gate_addr [0:7];
wire [ 7:0] gate_cs_n;
wire        gate_pixel_half;

`include "addr.vh"
`endif

jtargus_objaddr uut(
    .x          ( x          ),
    .draw_y     ( draw_y     ),
    .read_y     ( read_y     ),
    .row_sel    ( row_sel    ),
    .fx         ( fx         ),
    .flip       ( flip       ),
    .addr       ( addr       ),
    .cs_n       ( cs_n       ),
    .pixel_half ( pixel_half )
);

task automatic check_position;
    reg [7:0] expected_x, expected_y;
    reg [12:0] expected_addr;
    reg [3:0] expected_selects;
    begin
        expected_x = flip && row_sel ? 8'd255 - x : x;
        expected_y = row_sel ? (flip ? 8'd255 - read_y : read_y) : draw_y;
        expected_addr = {expected_y[5:0], expected_x[7:1]};
        case (expected_y[7:6])
            2'd0: expected_selects = 4'b1110;
            2'd1: expected_selects = 4'b1101;
            2'd2: expected_selects = 4'b1011;
            2'd3: expected_selects = 4'b0111;
        endcase
        #1;
        if (fx !== (flip && row_sel)) $fatal(1, "FAIL horizontal inversion");
        if ({cs_n, addr, pixel_half} !== {expected_selects, expected_addr, expected_x[0]})
            $fatal(1, "FAIL RTL at mode %b x=%h draw_y=%h read_y=%h: cs_n=%b addr=%h half=%b",
                {row_sel, flip}, x, draw_y, read_y, cs_n, addr, pixel_half);
`ifdef ARGUS_GATE_TEST
        for (int chip = 0; chip < 8; chip++) begin
            if (gate_addr[chip] !== addr || gate_cs_n[chip] !== cs_n[chip % 4])
                $fatal(1, "FAIL SRAM %0d at mode %b x=%h draw_y=%h read_y=%h: KiCad %b/%h, RTL %b/%h",
                    chip, {row_sel, flip}, x, draw_y, read_y,
                    gate_cs_n[chip], gate_addr[chip], cs_n[chip % 4], addr);
        end
        if (gate_pixel_half !== pixel_half)
            $fatal(1, "FAIL pixel half at mode %b x=%h draw_y=%h read_y=%h: KiCad %b, RTL %b",
                {row_sel, flip}, x, draw_y, read_y, gate_pixel_half, pixel_half);
`endif
    end
endtask

`ifdef SIMULATION
initial begin
    $dumpfile("test.lxt");
    $dumpvars(0, uut);
end
`endif

initial begin
    for (int mode = 0; mode < 4; mode++) begin
        {row_sel, flip} = mode[1:0];
        for (int y = 0; y < 256; y++) begin
            draw_y = y[7:0];
            read_y = y[7:0] + 8'h63;
            for (int column = 0; column < 256; column++) begin
                x = column[7:0];
                check_position();
            end
        end
        x = 8'ha7;
        for (int y = 0; y < 256; y++) begin
            draw_y = row_sel ? y[7:0] : 8'h6d;
            read_y = row_sel ? 8'h92 : y[7:0];
            check_position();
        end
    end
    $display("PASS Argus object image addresses in 4 modes over 65536 positions and 256 inactive row values each");
    $finish;
end

endmodule
