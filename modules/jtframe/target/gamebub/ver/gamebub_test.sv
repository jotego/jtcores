// SPDX-License-Identifier: GPL-3.0-or-later
`timescale 1ns/1ps
`include "jtframe_defs.svh"
module gamebub_test #(parameter real ACCESS=6.0);
    bit refclk;
    always #10 refclk = ~refclk;
    wire sys, dpi, locked, reset, dotclk, de, vsync;
    wire [23:0] rgb;
    wire clk, ras_n, cas_n, we_n;
    wire [1:0] cke, cs_n, dqm, ba;
    wire [12:0] addr;
    wire [15:0] dq;
    wire ce_n, oe_n, wr_n, dir;
    wire [17:0] address;
    wire [1:0] mask_n;
    wire [15:0] din, dout;
    bit [11:0] buttons;

    // Same clock feedback and reset as framework/verilog/handheld/top.sv.
    // The undocked AV clock mux selects DPI throughout this simulation.
    pll_reset_generator rst(.clk(sys), .clk_locked(locked), .reset);
    HandheldTop dut (
        .clock(sys), .reset, .io_clockIn50Mhz(refclk),
        .io_clockOutSys(sys), .io_clockOutDpi(dpi), .io_clockOutLocked(locked),
        .io_clock_av(dpi), .io_hdmiCx(10'd0), .io_hdmiCy(10'd0),
        .io_lcd_dotclk(dotclk), .io_lcd_vsync(vsync), .io_lcd_enable(de),
        .io_lcdDataR(rgb[23:16]), .io_lcdDataG(rgb[15:8]), .io_lcdDataB(rgb[7:0]),
        .io_mcuSpiChipSelect(1'b1), .io_mcuSpiDataIn(4'd0), .io_mcuSpiClock(1'b0),
        .io_buttons_right(~buttons[0]), .io_buttons_left(~buttons[1]),
        .io_buttons_down(~buttons[2]), .io_buttons_up(~buttons[3]),
        .io_buttons_a(~buttons[4]), .io_buttons_b(~buttons[5]),
        .io_buttons_x(~buttons[6]), .io_buttons_y(~buttons[7]),
        .io_buttons_l(~buttons[8]), .io_buttons_r(~buttons[9]),
        .io_buttons_start(~buttons[10]), .io_buttons_select(~buttons[11]),
        .io_sdram_clock(clk), .io_sdram_cke(cke), .io_sdram_cs(cs_n),
        .io_sdram_ras(ras_n), .io_sdram_cas(cas_n), .io_sdram_we(we_n),
        .io_sdram_bank(ba), .io_sdram_address(addr), .io_sdram_dqm(dqm), .io_sdram_dq(dq),
        .io_sram_ceN(ce_n), .io_sram_oeN(oe_n), .io_sram_weN(wr_n),
        .io_sram_address(address), .io_sram_writeMaskN(mask_n),
        .io_sram_dataIn(din), .io_sram_dataOut(dout), .io_sram_dataDir(dir)
    );

    for (genvar i=0; i<2; i++) begin : chips
        w9825g6kh #(.TCK(1.0e9 / `JTFRAME_MCLK), .ACCESS(ACCESS)) ram (
            .clk, .cke(cke[i]), .cs_n(cs_n[i]), .ras_n, .cas_n, .we_n, .addr, .ba, .dqm, .dq
        );
    end

    assign din = dir ? dout : 16'hzzzz;
    is61wv25616 sram (.addr(address), .ce_n(ce_n || reset), .oe_n, .we_n(wr_n),
                       .mask_n, .dq(din), .fpga_drive(dir));

    import "DPI-C" function int gamebub_buttons(input string path);
    string cab;
    int frames, limit, ms, pixels, source, reads, writes;
    int page_source [0:1];
    int displayed, line_pixels, columns, trace_start;
    bit page;
    bit capturing, last_vs, last_vb;
    bit [23:0] panel [0:720*480-1];
    // Validate the actual data pads during programming. Counting commands
    // alone misses an undriven bus, which reads as zero in Verilator.
    wire [15:0] prog_data = dut.core.extModule.prog_data;
    wire [15:0] write_mask = {{8{!dqm[1]}}, {8{!dqm[0]}}};
    always @(posedge clk) if (|(~cs_n & cke) && ras_n && !cas_n) begin
        if (cs_n == 0) $fatal(1, "Both SDRAM chips selected for a data transfer");
        if (we_n) reads++;
        else begin
            if (dut.core.extModule.ioctl_rom && ((dq ^ prog_data) & write_mask) !== 0)
                $fatal(1, "SDRAM write %0d, pins %h expected %h mask %b", writes, dq, prog_data, dqm);
            writes++;
        end
    end
    always @(posedge sys) begin
        last_vb <= dut.core.io_video_vblank;
        if (dut.spi.started && !last_vb && dut.core.io_video_vblank) begin
            source++;
            if (!dut.regDropFrame) page_source[dut.framebufferWriteIndex] <= source;
        end
    end

    task automatic save_panel;
        int f;
        f = $fopen("panel.rgb", "wb");
        if (f == 0) $fatal(1, "Cannot open panel.rgb");
        foreach (panel[i]) $fwrite(f, "%c%c%c", panel[i][23:16], panel[i][15:8], panel[i][7:0]);
        $fclose(f);
        if ($system($sformatf("convert -size 720x480 -depth 8 rgb:panel.rgb ../../../frames/frame_%05d.png", frames)) != 0)
            $fatal(1, "Cannot convert LCD frame");
    endtask

    task automatic pass;
        $display("PASS Game Bub %0d LCD frames, %0d source frames, %0d SDRAM reads, %0d writes",
                 frames, source, reads, writes);
        $finish;
    endtask

    // ILI9806E scans 480 pixels per column. Rev 4 shows 720 of the
    // 800 columns, starting at (800 - 720) / 2 + displayOffsetX.
    always @(posedge dotclk) if (dut.spi.started) begin
        last_vs <= vsync;
        if (vsync && !last_vs) begin
            if (capturing && columns != 800) $fatal(1, "Short LCD frame (%0d columns)", columns);
            capturing = 1;
            pixels = 0;
            columns = 0;
        end
        if (de && capturing) begin
            if (pixels >= 800*480) $fatal(1, "Long LCD frame");
            if (pixels == 0) begin
                page = dut.framebufferIndex;
                displayed = page_source[page];
            end
            if (page != dut.framebufferIndex) $fatal(1, "LCD page changed during scan");
            if (pixels >= 12*480 && pixels < 732*480)
                panel[(pixels%480)*720 + pixels/480-12] = rgb;
            pixels++;
            line_pixels++;
        end else if (line_pixels != 0) begin
            if (line_pixels != 480) $fatal(1, "LCD column %0d has %0d pixels", columns, line_pixels);
            line_pixels = 0;
            columns++;
            if (columns == 800) begin
                frames++;
                $display("LCD %0d, page %0d, source %0d", frames, page, displayed);
                $fflush();
                if ($test$plusargs("video")) save_panel();
                if (frames == limit) pass();
            end
        end
    end

    initial if ($value$plusargs("trace=%d", trace_start)) begin
        wait (dut.spi.started && frames >= trace_start);
        $dumpfile("../../../test.vcd");
        $dumpvars(0, gamebub_test);
    end

    initial begin
        int keys;
        if (!$value$plusargs("frames=%d", limit)) limit = 0;
        if (!$value$plusargs("ms=%d", ms)) ms = 1;
        if (limit < 0 || ms <= 0) $fatal(1, "Invalid simulation length");
        if ($value$plusargs("cab=%s", cab)) begin
            keys = gamebub_buttons(cab);
            wait (dut.spi.started);
            while (keys >= 0) begin
                buttons = keys[11:0];
                @(posedge dut.core.io_video_vblank);
                keys = gamebub_buttons(cab);
            end
            buttons = 0;
            if (limit == 0) pass();
        end
    end
    initial begin
        wait (dut.spi.started);
        if (limit == 0 && cab == "") begin
            repeat (ms) #1ms;
            pass();
        end else if (limit > 0) begin
            repeat (limit + 1) #100ms;
            $fatal(1, "LCD timeout");
        end
    end
endmodule
