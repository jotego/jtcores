// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps

module gamebub_hdmi_lines_tb;
    reg src_clk=0, dst_clk=0;
    always #10 src_clk = ~src_clk;
    always #17 dst_clk = ~dst_clk;

    reg src_reset=1, dst_reset=1, src_vblank=0, src_write=0, native_active=0, read_enable=0;
    reg [2:0] src_x=0, read_x=0;
    reg [1:0] src_y=0, read_y=0;
    reg [7:0] src_pixel=0;
    reg [9:0] hdmi_x=1, hdmi_y=32;
    wire [7:0] pixel;
    wire [1:0] v_adjust;
    wire frame_ready;

    gamebub_hdmi_lines #(.WIDTH(8), .HEIGHT(4), .BITS(8)) dut(
        .src_clk(src_clk), .src_reset(src_reset), .src_vblank(src_vblank),
        .src_write(src_write), .src_x(src_x), .src_y(src_y), .src_pixel(src_pixel),
        .dst_clk(dst_clk), .dst_reset(dst_reset), .native_active(native_active),
        .hdmi_x(hdmi_x), .hdmi_y(hdmi_y), .frame_height(10'd40),
        .read_enable(read_enable), .read_x(read_x), .read_y(read_y),
        .pixel(pixel), .v_adjust(v_adjust), .frame_ready(frame_ready)
    );

    task start_frame;
        @(negedge src_clk); src_vblank = 1;
        repeat (8) @(negedge src_clk);
        src_vblank = 0;
    endtask

    task write_row(input integer row, input integer value);
        integer col;
        for (col=0; col<8; col=col+1) begin
            @(negedge src_clk);
            src_y = row[1:0];
            src_x = col[2:0];
            src_write = 1;
            src_pixel = 8'(value + col);
        end
        @(negedge src_clk); src_write = 0;
    endtask

    task latch_frame;
        repeat (20) @(negedge dst_clk);
        hdmi_y = 39;
        hdmi_x = 0;
        @(negedge dst_clk);
        hdmi_y = 0;
        hdmi_x = 1;
    endtask

    task check_pixel(input integer row, input integer col, input integer value);
        @(negedge dst_clk);
        read_y = row[1:0];
        read_x = col[2:0];
        read_enable = 1;
        @(negedge dst_clk);
        if (pixel !== 8'(value)) $fatal(1, "row %0d, column %0d: expected %0d, got %0d", row,col,value,pixel);
        read_enable = 0;
    endtask

    integer frame;
    initial begin
        repeat (20) @(negedge dst_clk);
        dst_reset=0; src_reset=0; native_active=1;
        start_frame();
        write_row(0, 40);
        latch_frame();
        if (!frame_ready || v_adjust != 0) $fatal(1, "on-phase capture failed");
        check_pixel(0, 5, 45);
        check_pixel(1, 5, 0);
        write_row(1, 70);
        repeat (12) @(negedge dst_clk);
        check_pixel(1, 5, 75);

        // A late reference requests one more back-porch line.
        hdmi_y = 38;
        start_frame();
        write_row(0, 100);
        latch_frame();
        if (frame_ready || v_adjust != 1) $fatal(1, "late phase correction failed");
        check_pixel(0, 5, 0);

        // An early reference requests one fewer back-porch line.
        hdmi_y = 20;
        start_frame();
        write_row(0, 110);
        latch_frame();
        if (frame_ready || v_adjust != 2) $fatal(1, "early phase correction failed");

        // Verify slot reuse with multiple source frames and no mixed rows.
        for (frame=0; frame<25; frame=frame+1) begin
            hdmi_y = 32;
            start_frame();
            write_row(0, frame+16);
            write_row(1, frame+32);
            write_row(2, frame+64);
            write_row(3, frame+96);
            latch_frame();
            if (!frame_ready || v_adjust != 0) $fatal(1, "acquired frame failed");
            check_pixel(0, 4, frame+20);
            check_pixel(3, 7, frame+103);
        end
        if (!dut.raster_fixed) $fatal(1, "raster did not settle");
        // A 24-line displacement must lose lock and recover in Native mode.
        // Model the transmitter adding one back-porch line per correction.
        hdmi_y = 16;
        start_frame();
        write_row(0, 170);
        latch_frame();
        if (frame_ready || v_adjust != 0 || !dut.raster_fixed)
            $fatal(1, "one invalid frame should hold the raster");
        check_pixel(0, 5, 0);

        for (frame=0; frame<23; frame=frame+1) begin
            hdmi_y = (16 + 40 - frame) % 40;
            start_frame();
            write_row(0, 180);
            latch_frame();
            if (v_adjust != 1 || dut.raster_fixed)
                $fatal(1, "failed to correct the shifted phase on frame %0d", frame);
        end
        for (frame=0; frame<3; frame=frame+1) begin
            hdmi_y = 33;
            start_frame();
            write_row(0, 200);
            latch_frame();
            if (!frame_ready || v_adjust != 0) $fatal(1, "recovered frame was rejected");
            check_pixel(0, 5, 205);
        end
        if (!dut.raster_fixed) $fatal(1, "recovered phase did not lock");
        @(negedge dst_clk); native_active=0;
        repeat (3) @(negedge dst_clk);
        if (frame_ready || v_adjust != 0) $fatal(1, "fallback failed");
        check_pixel(0, 5, 0);
        if (dut.raster_fixed) $fatal(1, "leaving Native held the raster lock");
        @(negedge dst_clk); native_active=1; hdmi_y=38;
        start_frame();
        write_row(0, 190);
        latch_frame();
        if (v_adjust != 1 || dut.raster_fixed) $fatal(1, "new Native session did not reacquire");
        $display("PASS: read guards, phase acquisition, loss of lock, and recovery");
        $finish;
    end
    initial begin
        #200000;
        $fatal(1, "test timed out");
    end
endmodule
