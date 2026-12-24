`timescale 1ns/1ps

module test;

reg clk = 0, rst = 1, pxl_cen = 0;
wire [8:0] h, v;
wire [7:0] ly;
wire v_active;
wire csync_n, h_window_n, h8_l, copy_cen, line_cen, frame_cen;
int pixels;

always #5 clk = ~clk;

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

`ifdef SIMULATION
initial begin
    $dumpfile("test.lxt");
    $dumpvars(1, test);
end
`endif

task automatic check_outputs(input int pixel_count);
    int line_index, column, row, latched_row;
    reg expected_h8, expected_window_n;
    line_index = pixel_count / 384;
    column = 128 + pixel_count % 384;
    row = 220 + line_index % 292;
    latched_row = column < 144 && line_index != 0 ? 220 + (line_index - 1) % 292 : row;
    expected_h8 = column >= 264 || (column < 136 && line_index != 0);
    expected_window_n = column < 176 || column > 207;
    if (v_active !== (row >= 272 && row < 496))
        $fatal(1, "FAIL vertical window V=%0d", row);
    if (csync_n !== (expected_window_n && (row < 224 || row > 231)))
        $fatal(1, "FAIL composite sync H=%0d V=%0d", column, row);
    if ({h, v, ly, h8_l, h_window_n} !==
        {9'(column), 9'(row), 8'(latched_row), expected_h8, expected_window_n})
        $fatal(1, "FAIL pixel=%0d H=%0d V=%0d LY=%0d H8_Q=%b WINDOW_N=%b",
            pixel_count, h, v, ly, h8_l, h_window_n);
endtask

task automatic step(input bit enabled);
    @(negedge clk);
    pxl_cen = enabled;
    #1;
    if (copy_cen !== (enabled && pixels[0]))
        $fatal(1, "FAIL copy enable at pixel %0d, pxl_cen=%b", pixels, enabled);
    if (line_cen !== (enabled && pixels % 384 == 383) ||
        frame_cen !== (enabled && pixels % (384 * 292) == 384 * 292 - 1))
        $fatal(1, "FAIL line/frame enable at pixel %0d, pxl_cen=%b", pixels, enabled);
    @(posedge clk);
    if (enabled) pixels++;
    #1;
    check_outputs(pixels);
endtask

task automatic reset_timer;
    @(negedge clk);
    rst = 1;
    pxl_cen = 0;
    @(posedge clk);
    #1;
    pixels = 0;
    check_outputs(pixels);
    if (copy_cen || line_cen || frame_cen) $fatal(1, "FAIL enables during reset");
    @(negedge clk);
    rst = 0;
endtask

initial begin
    reset_timer();
    repeat (52 * 384) step(1);
    reset_timer();
    repeat (2 * 384 * 292 + 17) begin
        if (pixels % 37 == 0 || pixels % 384 == 383) step(0);
        step(1);
    end
    $display("PASS Argus raster, H/V wraps, IC132 phases, IC62 capture, enable stalls and reset");
    $finish;
end

endmodule
