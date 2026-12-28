`timescale 1ns/1ps

`ifdef ARGUS_GATE_TEST
module argus_reference_ff(
    input clk, data, clr_n,
    output reg q = 1'b0,
    output q_n
);

assign q_n = !q;

always @(posedge clk or negedge clr_n)
    if (!clr_n) q <= 1'b0;
    else q <= data;

endmodule

module argus_reference(
    input osc,
    output v_active, rgb_en,
    output [8:0] h, v,
    output [7:0] ly,
    output v_window, h_window_n, h8_l, pxl, copy_clk, csync_n,
    output strobe, decode_n,
    output [1:0] pos_clear_n, erase_window,
    input [1:0] v8_hold, line_enable,
    output reg [1:0] dot_clear_n, bank_inhibit,
    output reg [1:0] h1_q3,
    output reg h3_q2, h1_q1
);

reg [1:0] h3_q4;

`include "argus_reference_wiring.vh"

endmodule

module gate_test;

reg osc = 0, clk = 0, rst = 1, pxl_cen = 0;
wire [8:0] h, v, board_h, board_v;
wire [7:0] ly, board_ly;
wire h_window_n, h8_l, board_window_n, board_h8_l, board_pxl;
wire line_cen, frame_cen, copy_cen, board_copy_clk;
reg line_step, frame_step, copy_step, prior_copy_clk;
reg [8:0] prior_h, prior_v;
int pixels, lines, frames, sync_pixels, copy_edges;
wire v_active, board_v_active, rgb_en;
int rgb_pixels[2];
reg expected_rgb;
wire v_window, csync_n, board_csync_n, strobe, decode_n, h3_q2, h1_q1;
wire late_strobe, late_decode_n;
wire [1:0] pos_clear_n, erase_window;
wire [1:0] clear_n, v8_hold, h1_q3, line_enable, dot_clear_n, bank_inhibit;
wire [8:0] dot_v = h >= 136 ? v : v == 220 ? 9'd511 : v - 9'd1;
wire [8:0] sampled_v = h >= 138 ? v : v == 220 ? 9'd511 : v - 9'd1;
reg expected_h3, expected_h1;
int decode_pixels;
int row_pixels[2], clear_pixels[2], erase_pixels[2];

assign #5 late_strobe = strobe;
assign #5 late_decode_n = decode_n;
argus_reference_ff sample_old(strobe, late_decode_n, 1'b1, clear_n[0], );
argus_reference_ff sample_new(late_strobe, decode_n, 1'b1, clear_n[1], );
for (genvar n = 0; n < 2; n++) begin : phase
    argus_reference_ff hold_v8(board_v[4], board_v[8], clear_n[n], v8_hold[n], );
    argus_reference_ff inverted_114b(board_v[2], 1'b1, !v8_hold[n], line_enable[n], );
end

argus_reference board(
    .line_enable, .dot_clear_n, .bank_inhibit, .erase_window,
    .rgb_en, .strobe, .decode_n, .h3_q2, .h1_q1, .v8_hold, .h1_q3,
    .pos_clear_n( pos_clear_n    ),
    .v_active   ( board_v_active ),
    .csync_n    ( board_csync_n  ),
    .v_window   ( v_window       ),
    .osc        ( osc            ),
    .h          ( board_h        ),
    .v          ( board_v        ),
    .ly         ( board_ly       ),
    .h_window_n ( board_window_n ),
    .h8_l       ( board_h8_l     ),
    .copy_clk   ( board_copy_clk ),
    .pxl        ( board_pxl      )
);

jtargus_timer uut(
    .rst        ( rst        ),
    .clk        ( clk        ),
    .pxl_cen    ( pxl_cen    ),
    .v_active   ( v_active   ),
    .csync_n    ( csync_n    ),
    .h          ( h          ),
    .v          ( v          ),
    .ly         ( ly         ),
    .h_window_n ( h_window_n ),
    .h8_l       ( h8_l       ),
    .copy_cen   ( copy_cen   ),
    .line_cen   ( line_cen   ),
    .frame_cen  ( frame_cen  )
);

task automatic oscillator_cycle;
    pxl_cen = !pxl_cen;
    #1;
    copy_step = copy_cen;
    prior_copy_clk = board_copy_clk;
    line_step = line_cen;
    frame_step = frame_cen;
    prior_h = board_h;
    prior_v = board_v;
    clk = 1;
    osc = 1;
    #41;
    if (board_pxl !== pxl_cen)
        $fatal(1, "FAIL IC128B clock division");
    clk = 0;
    osc = 0;
    #41;
endtask

initial begin
    do oscillator_cycle(); while (!(prior_v == 9'd511 && board_v == 9'd220));
    rst = 0;
    pixels = 0;
    lines = 0;
    frames = 0;
    sync_pixels = 0;
    copy_edges = 0;
    decode_pixels = 0;
    for (int i = 0; i < 2; i++) begin
        rgb_pixels[i] = 0;
        row_pixels[i] = 0;
        clear_pixels[i] = 0;
        erase_pixels[i] = 0;
    end
    expected_h3 = 0;
    expected_h1 = 0;
    repeat (2 * 2 * 384 * 292) begin
        oscillator_cycle();
        if (!prior_h[3] && h[3]) expected_h3 = !h[8];
        if (!prior_h[1] && h[1]) expected_h1 = expected_h3;
        if ({h3_q2, h1_q1} !== {expected_h3, expected_h1} || strobe !== !h[8])
            $fatal(1, "FAIL IC53/89/88 at H=%0d V=%0d", h, v);
        if (h1_q1 !== (h >= 138 && h < 266))
            $fatal(1, "FAIL IC51.5 at H=%0d", h);
        if (pos_clear_n !== ((h >= 138 && h < 266) ? ~h1_q3 : 2'b11))
            $fatal(1, "FAIL position clear at H=%0d V=%0d", h, v);
        if (erase_window !== ((h >= 138 && h < 266) ? 2'b00 : h1_q3))
            $fatal(1, "FAIL IC52D erase window at H=%0d V=%0d", h, v);
        if (h1_q3 !== {sampled_v >= 272 && sampled_v < 495, sampled_v >= 272 && sampled_v < 496})
            $fatal(1, "FAIL IC88 Q3 at H=%0d V=%0d", h, v);
        if (pxl_cen) begin
            if (!decode_n) decode_pixels++;
            for (int i = 0; i < 2; i++) begin
                if (h1_q3[i]) row_pixels[i]++;
                if (!pos_clear_n[i]) clear_pixels[i]++;
                if (erase_window[i]) erase_pixels[i]++;
            end
        end
        if (decode_n !== (v != 495) || clear_n !== {v != 495, v != 496})
            $fatal(1, "FAIL IC111/107/112A at H=%0d V=%0d clear=%b", h, v, clear_n);
        if (v8_hold !== {v >= 272 && v < 495, v >= 272 && v < 496})
            $fatal(1, "FAIL IC112B at H=%0d V=%0d hold=%b", h, v, v8_hold);
        if (line_enable !== {2{v < 272 || v >= 500}})
            $fatal(1, "FAIL IC114B at H=%0d V=%0d", h, v);
        if (dot_clear_n !== {2{dot_v < 272 || dot_v >= 500}})
            $fatal(1, "FAIL IC89.5 at H=%0d V=%0d", h, v);
        if (bank_inhibit !== {2{sampled_v >= 272 && sampled_v < 500}})
            $fatal(1, "FAIL IC88.3 at H=%0d V=%0d", h, v);
        if (copy_step !== (!prior_copy_clk && board_copy_clk))
            $fatal(1, "FAIL IC85C copy edge at H=%0d V=%0d", h, v);
        if (copy_step) copy_edges++;
        if (v_window !== (board_v >= 240 && board_v < 496))
            $fatal(1, "FAIL IC130A window at V%0d", board_v);
        if (v_active !== board_v_active || board_v_active !== (board_v >= 272 && board_v < 496))
            $fatal(1, "FAIL IC130B at V%0d", board_v);
        if (!board_pxl) begin
            expected_rgb = (h >= 268 || h < 140) &&
                (h >= 268 ? (v >= 272 && v < 496) : (v > 272 && v <= 496));
            if (rgb_en !== expected_rgb)
                $fatal(1, "FAIL IC152 H=%0d V=%0d RGB=%b", h, v, rgb_en);
            if (rgb_en) rgb_pixels[frames]++;
        end
        if (csync_n !== board_csync_n)
            $fatal(1, "FAIL IC116 Y4 and IC133D at H=%0d V=%0d", h, v);
        if (pxl_cen && !csync_n) sync_pixels++;
        if (pxl_cen) pixels++;
        if (line_step) lines++;
        if (frame_step) frames++;
        if ({h, v} !== {board_h, board_v} ||
            line_step !== (prior_h[8] && !board_h[8]) ||
            frame_step !== (prior_v[8] && !board_v[8]))
            $fatal(1, "FAIL counter/enable at pixel %0d, RTL H/V %0d/%0d, gates %0d/%0d",
                pixels, h, v, board_h, board_v);
        if (pixels >= 16 && {ly, h8_l, h_window_n} !== {board_ly, board_h8_l, board_window_n})
            $fatal(1, "FAIL IC62/IC132 at H=%0d V=%0d, RTL %h/%b/%b, gates %h/%b/%b",
                h, v, ly, h8_l, h_window_n, board_ly, board_h8_l, board_window_n);
    end
    if (pixels != 2 * 384 * 292 || lines != 2 * 292 || frames != 2)
        $fatal(1, "FAIL geometry %0d pixels, %0d lines, %0d frames", pixels, lines, frames);
    for (int i = 0; i < 2; i++) begin
        if (row_pixels[i] != frames * (224-i) * 384 || clear_pixels[i] != frames * (224-i) * 128)
            $fatal(1, "FAIL IC88.15 V%0d row %0d clear %0d", 496-i, row_pixels[i], clear_pixels[i]);
        if (erase_pixels[i] != frames * (224-i) * 256)
            $fatal(1, "FAIL IC52.11 V%0d erase %0d", 496-i, erase_pixels[i]);
        $display("PASS IC52D V%0d erase window %0d pixel periods per frame", 496-i, erase_pixels[i] / frames);
        $display("PASS V%0d ROW_SEL %0d lines and %0d position clear pixels per frame",
            496-i, row_pixels[i] / (frames * 384), clear_pixels[i] / frames);
    end
    if (rgb_pixels[0] != 256 * 224 || rgb_pixels[1] != 256 * 224)
        $fatal(1, "FAIL RGB clear totals %0d %0d", rgb_pixels[0], rgb_pixels[1]);
    $display("PASS IC152B on H3, 224 spans of 256 pixels per frame");
    if (decode_pixels != 2 * 384)
        $fatal(1, "FAIL V495 width %0d", decode_pixels);
    $display("PASS IC114B and IC89/88, dot and buffer windows span 64 lines for both skews");
    $display("PASS IC53/89/88 and IC111/107/112, one clear line at V495 or V496");
    if (copy_edges != 2 * 292 * 192)
        $fatal(1, "FAIL copy clock count %0d", copy_edges);
    $display("PASS IC128A through J1/J2 and IC85C, %0d rising copy edges", copy_edges);
    if (sync_pixels != 2 * (292 * 32 + 8 * (384 - 32)))
        $fatal(1, "FAIL sync width %0d", sync_pixels);
    $display("PASS IC130B V272-495, IC116 and IC133D, %0d low sync pixels over two frames", sync_pixels);
    $display("PASS schematic gates vs RTL for %0d pixels, %0d lines, %0d frame wraps", pixels, lines, frames);
    $finish;
end

initial begin
    #100_000_000;
    $fatal(1, "FAIL gate reference timeout");
end

endmodule
`endif
